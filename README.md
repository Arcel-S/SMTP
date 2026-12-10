# Panduan Setup Mail Server (Postfix + Dovecot)

Panduan universal untuk **Linux**, **WSL (Windows)**, dan **macOS** dengan domain lokal `labifitera`.
Semua langkah — mulai dari instalasi, konfigurasi, pengiriman, hingga **membaca isi email yang masuk** — cukup dijalankan berurutan di **1 terminal saja**.

> **Pengguna macOS (Disarankan):**
> macOS tidak memakai `apt`, `systemctl`, maupun `adduser`. Cara paling mudah agar semua langkah di bawah berjalan 100% sama adalah memakai container Ubuntu lewat Docker:
> ```bash
> docker run -it --hostname labifitera --name mailserver ubuntu:22.04 bash
> ```
> *(Di dalam container Anda sudah langsung `root`, jadi lewati `sudo su` di Langkah 1. Jika ingin instal langsung di macOS tanpa Docker, lihat [Lampiran Native macOS](#lampiran-native-macos-tanpa-docker) di bawah.)*

---

### 1. Login Root & Instal Paket
Masuk ke mode root terlebih dahulu *(lewati perintah ini jika sudah `#` / di Docker)*:

```bash
sudo su
```

Setelah masuk sebagai root (`#`), perbarui repositori lalu instal Postfix, Dovecot, dan `mailutils`:

```bash
apt update && apt install -y postfix dovecot-imapd dovecot-pop3d mailutils
```

> Saat layar biru **Postfix Configuration** muncul:
> - **General type of mail configuration:** pilih `Internet Site`
> - **System mail name:** hapus nama bawaan, ketik `labifitera`

---

### 2. Daftarkan Domain Lokal di `/etc/hosts`
Petakan IP lokal `127.0.0.1` ke domain `labifitera`:

```bash
grep -qE '(^|[[:space:]])labifitera([[:space:]]|$)' /etc/hosts || echo "127.0.0.1   labifitera" >> /etc/hosts
```

---

### 3. Konfigurasi Utama Postfix (`/etc/postfix/main.cf`)
Cadangkan file bawaan lalu isi konfigurasi utama Postfix:

```bash
[ -f /etc/postfix/main.cf.bak ] || cp /etc/postfix/main.cf /etc/postfix/main.cf.bak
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
[ -f /etc/postfix/master.cf.bak ] || cp /etc/postfix/master.cf /etc/postfix/master.cf.bak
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

### 5. Konfigurasi Dovecot (Otomatis Dovecot 2.3 & 2.4)
Otomatis menyesuaikan sintaks Dovecot 2.3 (Ubuntu 22.04) maupun Dovecot 2.4 (Ubuntu 24.10+), serta membuka port IMAP 143, POP3 110, dan socket auth Postfix:

```bash
if dovecot --version | grep -qE '^2\.[0-3]\.'; then
  cat << 'EOF' >> /etc/dovecot/conf.d/10-mail.conf
mail_location = maildir:~/Maildir
EOF
  cat << 'EOF' >> /etc/dovecot/conf.d/10-auth.conf
auth_mechanisms = plain login
disable_plaintext_auth = no
EOF
else
  cat << 'EOF' >> /etc/dovecot/conf.d/10-mail.conf
mail_driver = maildir
mail_path = ~/Maildir
EOF
  cat << 'EOF' >> /etc/dovecot/conf.d/10-auth.conf
auth_mechanisms = plain login
auth_allow_cleartext = yes
EOF
fi

[ -f /etc/dovecot/conf.d/10-master.conf.bak ] || cp /etc/dovecot/conf.d/10-master.conf /etc/dovecot/conf.d/10-master.conf.bak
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
id rosemail >/dev/null 2>&1 || adduser rosemail
mkdir -p /home/rosemail/Maildir/{cur,new,tmp}
chown -R rosemail:rosemail /home/rosemail/Maildir
```

---

### 7. Restart, Enable & Cek Layanan
Otomatis memakai `systemctl` (Linux/WSL systemd) atau `service` (WSL tanpa systemd/Docker):

```bash
if [ -d /run/systemd/system ]; then
  systemctl restart postfix dovecot
  systemctl enable postfix dovecot
  systemctl status postfix dovecot --no-pager
else
  service postfix restart
  service dovecot restart
  service postfix status
  service dovecot status
fi
postfix check
doveconf -n
```

---

### 8. Pengujian Kirim & Baca Email
Langkah ini langsung menguji **pengiriman email** ke `rosemail@labifitera` sekaligus **membaca isi email yang masuk** di folder `Maildir/new/` (tetap di terminal yang sama):

```bash
SENDER="${SUDO_USER:-$(id -nu 1000 2>/dev/null || echo root)}"
su - "$SENDER" -c 'echo "Email uji dari praktikum mail server" | mail -s "Uji Berhasil" rosemail@labifitera'
sleep 2
ls -la /home/rosemail/Maildir/new/
cat /home/rosemail/Maildir/new/*
```

> - `ls -la .../new/` memastikan file email masuk sudah terbentuk di `Maildir`.
> - `cat .../new/*` menampilkan header lengkap dan isi pesan (`Email uji dari praktikum mail server`).
> - *(Opsional)* Jika ingin memantau log pengiriman secara live di terminal ke-2: `tail -f /var/log/mail.log`.

---

### Lampiran: Native macOS (Tanpa Docker)
macOS sudah memiliki `postfix` dan `mail` bawaan, sedangkan Dovecot diinstal lewat [Homebrew](https://brew.sh):

```bash
# 1. Instal Dovecot & siapkan konfigurasi
brew install dovecot
DOVECOT_DIR="$(brew --prefix)/etc/dovecot"
[ -d "$DOVECOT_DIR/conf.d" ] || cp -r "$(brew --prefix)/opt/dovecot/share/doc/dovecot/example-config/"* "$DOVECOT_DIR/"

# 2. Daftarkan domain lokal
grep -qE '(^|[[:space:]])labifitera([[:space:]]|$)' /etc/hosts || echo "127.0.0.1   labifitera" | sudo tee -a /etc/hosts

# 3. Konfigurasi Postfix & Dovecot macOS
sudo postconf -e "myhostname = labifitera" "mydomain = labifitera" "myorigin = \$mydomain" \
  "mydestination = \$myhostname, localhost.\$mydomain, localhost, \$mydomain" "home_mailbox = Maildir/"
if dovecot --version | grep -qE '^2\.[0-3]\.'; then
  echo "mail_location = maildir:~/Maildir" >> "$DOVECOT_DIR/conf.d/10-mail.conf"
  printf "auth_mechanisms = plain login\ndisable_plaintext_auth = no\n" >> "$DOVECOT_DIR/conf.d/10-auth.conf"
else
  printf "mail_driver = maildir\nmail_path = ~/Maildir\n" >> "$DOVECOT_DIR/conf.d/10-mail.conf"
  printf "auth_mechanisms = plain login\nauth_allow_cleartext = yes\n" >> "$DOVECOT_DIR/conf.d/10-auth.conf"
fi
echo "ssl = no" >> "$DOVECOT_DIR/conf.d/10-ssl.conf"

# 4. Buat user 'rosemail' lewat System Settings > Users & Groups (atau ganti 'rosemail' dengan username macOS Anda)
sudo mkdir -p /Users/rosemail/Maildir/{cur,new,tmp}
sudo chown -R rosemail:staff /Users/rosemail/Maildir

# 5. Jalankan Postfix & Dovecot
sudo postfix start || sudo postfix reload
sudo brew services start dovecot

# 6. Uji kirim & baca email
echo "Email uji dari macOS" | mail -s "Uji Berhasil" rosemail@labifitera
sleep 2
sudo ls -la /Users/rosemail/Maildir/new/
sudo cat /Users/rosemail/Maildir/new/*
```
> Catatan: pada macOS native, file sertifikat `/etc/ssl/private/ssl-cert-snakeoil.key` tidak tersedia secara bawaan, dan lokasi config Dovecot berada di `$(brew --prefix)/etc/dovecot` (bukan `/etc/dovecot`). Untuk kesesuaian penuh dengan modul praktikum Ubuntu, tetap disarankan memakai **Docker Ubuntu** pada catatan di bagian atas.
