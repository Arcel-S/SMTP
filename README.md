# Panduan Setup Mail Server (Postfix + Dovecot)

Domain lokal: `labifitera`

---

### 1. Login Root & Instal Paket
Masuk ke mode root, perbarui repositori, lalu instal Postfix, Dovecot, dan `mailutils`:

```bash
sudo su
apt update
apt install postfix dovecot-imapd dovecot-pop3d mailutils -y
```

> Saat layar biru **Postfix Configuration** muncul:
> - **General type of mail configuration:** pilih `Internet Site`
> - **System mail name:** hapus nama bawaan, ketik `labifitera`

---

### 2. Daftarkan Domain Lokal di `/etc/hosts`
Petakan IP lokal `127.0.0.1` ke domain `labifitera`:

```bash
cat << 'EOF' >> /etc/hosts
127.0.0.1   labifitera
EOF
```

---

### 3. Konfigurasi Utama Postfix (`/etc/postfix/main.cf`)
Cadangkan file bawaan lalu isi konfigurasi utama Postfix:

```bash
cp /etc/postfix/main.cf /etc/postfix/main.cf.bak
cat << 'EOF' > /etc/postfix/main.cf
compatibility_level = 3.9
myorigin = $mydomain
smtpd_banner = $myhostname ESMTP $mail_name (Ubuntu)
inet_protocols = ipv4
mynetworks_style = host
mynetworks = 127.0.0.0/8 [::ffff:127.0.0.0]/104 [::1]/128

myhostname = labifitera
mydomain = labifitera
mydestination = $myhostname, localhost.$mydomain, localhost, $mydomain

mailbox_size_limit = 0
mailbox_command =
home_mailbox = Maildir/
alias_maps = hash:/etc/aliases
alias_database = hash:/etc/aliases
biff = no
recipient_delimiter = +
relayhost =
cyrus_sasl_config_path = /etc/postfix/sasl

smtpd_tls_key_file = /etc/ssl/private/ssl-cert-snakeoil.key
smtpd_tls_cert_file = /etc/ssl/certs/ssl-cert-snakeoil.pem
smtpd_tls_security_level = may
smtp_tls_CAfile = /etc/ssl/certs/ca-certificates.crt
smtp_tls_security_level = may
smtp_tls_session_cache_database = btree:${data_directory}/smtp_scache

smtpd_sasl_type = dovecot
smtpd_sasl_path = private/auth
smtpd_sasl_auth_enable = yes
smtpd_sasl_security_options = noanonymous
smtpd_relay_restrictions = permit_mynetworks permit_sasl_authenticated defer_unauth_destination

inet_interfaces = all
append_dot_mydomain = no
EOF
```

---

### 4. Aktifkan Port Submission 587 (`/etc/postfix/master.cf`)
Cadangkan file bawaan lalu aktifkan layanan `submission` (port 587) dengan TLS dan SASL:

```bash
cp /etc/postfix/master.cf /etc/postfix/master.cf.bak
cat << 'EOF' > /etc/postfix/master.cf
smtp      inet  n       -       y       -       -       smtpd
submission inet n       -       y       -       -       smtpd
  -o syslog_name=postfix/submission
  -o smtpd_tls_security_level=encrypt
  -o smtpd_sasl_auth_enable=yes
  -o smtpd_client_restrictions=permit_sasl_authenticated,reject
pickup    unix  n       -       y       60      1       pickup
cleanup   unix  n       -       y       -       0       cleanup
qmgr      unix  n       -       n       300     1       qmgr
tlsmgr    unix  -       -       y       1000?   1       tlsmgr
rewrite   unix  -       -       y       -       -       trivial-rewrite
bounce    unix  -       -       y       -       0       bounce
defer     unix  -       -       y       -       0       bounce
trace     unix  -       -       y       -       0       bounce
verify    unix  -       -       y       -       1       verify
flush     unix  n       -       y       1000?   0       flush
proxymap  unix  -       -       n       -       -       proxymap
proxywrite unix -       -       n       -       1       proxymap
smtp      unix  -       -       y       -       -       smtp
relay     unix  -       -       y       -       -       smtp
        -o syslog_name=postfix/$service_name
showq     unix  n       -       y       -       -       showq
error     unix  -       -       y       -       -       error
retry     unix  -       -       y       -       -       error
discard   unix  -       -       y       -       -       discard
local     unix  -       -       n       -       -       local
virtual   unix  -       -       n       -       -       virtual
lmtp      unix  -       -       y       -       -       lmtp
anvil     unix  -       -       y       -       1       anvil
scache    unix  -       -       y       -       1       scache
postlog   unix-dgram n  -       n       -       1       postlogd
EOF
```

---

### 5. Konfigurasi Dovecot (`10-mail.conf`, `10-auth.conf`, `10-master.conf`)
Atur format penyimpanan `Maildir`, metode login, dan socket autentikasi untuk Postfix:

```bash
cat << 'EOF' >> /etc/dovecot/conf.d/10-mail.conf
mail_driver = maildir
mail_path = ~/Maildir
EOF

cat << 'EOF' >> /etc/dovecot/conf.d/10-auth.conf
auth_mechanisms = plain login
auth_allow_cleartext = yes
EOF

cp /etc/dovecot/conf.d/10-master.conf /etc/dovecot/conf.d/10-master.conf.bak
cat << 'EOF' > /etc/dovecot/conf.d/10-master.conf
service imap-login {
  inet_listener imap {
    port = 143
  }
}

service pop3-login {
  inet_listener pop3 {
    port = 110
  }
}

service auth {
  unix_listener /var/spool/postfix/private/auth {
    mode = 0660
    user = postfix
    group = postfix
  }
}
EOF
```

---

### 6. Buat User Mail & Direktori `Maildir`
Buat user baru `rosemail` beserta folder penyimpanan emailnya:

```bash
adduser rosemail
mkdir -p /home/rosemail/Maildir/{cur,new,tmp}
chown -R rosemail:rosemail /home/rosemail/Maildir
```

---

### 7. Restart, Enable & Cek Validitas Layanan
Jalankan ulang Postfix dan Dovecot lalu pastikan konfigurasi valid tanpa error:

```bash
systemctl restart postfix dovecot
systemctl enable postfix dovecot
systemctl status postfix dovecot --no-pager
postfix check
doveconf -n
```

---

### 8. Pengujian Mail Server
Kirim email uji dari akun non-root (`arcel`) ke `rosemail@labifitera` dan cek isi kotak masuk:

```bash
su - arcel -c 'echo "Email uji dari praktikum mail server" | mail -s "Uji Berhasil" rosemail@labifitera'
ls -la /home/rosemail/Maildir/new/
cat /home/rosemail/Maildir/new/*
```
