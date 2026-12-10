#!/bin/bash
# ==============================================================================
# Setup Mail Server (Postfix + Dovecot + Maildir) - Domain: labifitera
# Cara pakai:
#   chmod +x setup-mail.sh && sudo ./setup-mail.sh
# ==============================================================================
set -e

if [ "$(id -u)" -ne 0 ]; then
  echo "Error: jalankan sebagai root (sudo ./setup-mail.sh)"
  exit 1
fi

echo "=== [1/8] Update & Instalasi Paket (Postfix, Dovecot, Mailutils) ==="
# Otomatis isi dialog Postfix: Internet Site & System mail name = labifitera
printf "postfix postfix/mailname string labifitera\npostfix postfix/main_mailer_type select Internet Site\n" | debconf-set-selections
DEBIAN_FRONTEND=noninteractive apt update
DEBIAN_FRONTEND=noninteractive apt install -y postfix dovecot-imapd dovecot-pop3d mailutils

echo "=== [2/8] Daftarkan Domain Lokal di /etc/hosts ==="
grep -qE '(^|[[:space:]])labifitera([[:space:]]|$)' /etc/hosts || echo "127.0.0.1   labifitera" >> /etc/hosts

echo "=== [3/8] Konfigurasi Utama Postfix (/etc/postfix/main.cf) ==="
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

echo "=== [4/8] Aktifkan Port Submission 587 (/etc/postfix/master.cf) ==="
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

echo "=== [5/8] Konfigurasi Dovecot (Maildir, Auth, Socket) ==="
grep -q 'mail_driver = maildir' /etc/dovecot/conf.d/10-mail.conf || cat << 'EOF' >> /etc/dovecot/conf.d/10-mail.conf
mail_driver = maildir
mail_path = ~/Maildir
EOF

grep -q 'auth_mechanisms = plain login' /etc/dovecot/conf.d/10-auth.conf || cat << 'EOF' >> /etc/dovecot/conf.d/10-auth.conf
auth_mechanisms = plain login
auth_allow_cleartext = yes
EOF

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

echo "=== [6/8] Buat User Mail (rosemail) & Direktori Maildir ==="
id rosemail &>/dev/null || adduser rosemail
mkdir -p /home/rosemail/Maildir/{cur,new,tmp}
chown -R rosemail:rosemail /home/rosemail/Maildir

echo "=== [7/8] Restart, Enable & Cek Validitas Layanan ==="
systemctl restart postfix dovecot
systemctl enable postfix dovecot
systemctl status postfix dovecot --no-pager
postfix check
doveconf -n

echo "=== [8/8] Uji Kirim & Baca Email ke rosemail@labifitera ==="
SENDER="${SUDO_USER:-arcel}"
su - "$SENDER" -c 'echo "Email uji dari praktikum mail server" | mail -s "Uji Berhasil" rosemail@labifitera'
sleep 2
ls -la /home/rosemail/Maildir/new/
cat /home/rosemail/Maildir/new/*
