#!/usr/bin/env bash

# Creates a local CA and host certificates for the Vagrant machines,
# with both serverAuth and clientAuth.
#
# Zabbix TLS between server, proxy and agent needs the TLS Client
# Authentication EKU (clientAuth) on the side that connects. Let's
# Encrypt no longer issues it: the default profile dropped it on
# 2026-02-11 and the tlsclient profile was retired on 2026-07-08.
# https://letsencrypt.org/2025/05/14/ending-tls-client-authentication

set -e

mkdir -p files/pki/ca files/pki/certs

if [ ! -e files/pki/ca/Vagrant_Root_CA.key ] || [ ! -e files/pki/ca/Vagrant_Root_CA.crt ]; then
  echo "Creating root CA"
  openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
    -keyout files/pki/ca/Vagrant_Root_CA.key \
    -subj '/O=ansible_collections/OU=community.zabbix/CN=Vagrant Root CA' -days 7300 \
    -x509 \
    -extensions v3_ca \
      -addext 'keyUsage = critical, cRLSign, keyCertSign' \
    -out files/pki/ca/Vagrant_Root_CA.crt
fi

if [ ! -e files/pki/ca/Vagrant_Intermediate_CA.key ] || [ ! -e files/pki/ca/Vagrant_Intermediate_CA.crt ] || \
   ! openssl verify -CAfile files/pki/ca/Vagrant_Root_CA.crt files/pki/ca/Vagrant_Intermediate_CA.crt &> /dev/null; then
  echo "Creating intermediate CA"
  openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
    -keyout files/pki/ca/Vagrant_Intermediate_CA.key \
    -subj '/O=ansible_collections/OU=community.zabbix/CN=Vagrant Intermediate CA' -days 3650 \
    -CA files/pki/ca/Vagrant_Root_CA.crt -CAkey files/pki/ca/Vagrant_Root_CA.key \
    -extensions v3_ca \
      -addext 'keyUsage = critical, cRLSign, keyCertSign' \
      -addext 'basicConstraints = critical, CA:true, pathlen:0' \
    -out files/pki/ca/Vagrant_Intermediate_CA.crt
fi

declare -A certificate_days=(
  [zabbix-aio]=365
  [zabbix-server-db]=365
  [zabbix-server]=365
  [zabbix-proxy]=365
  [zabbix-web]=365
)

for hostname in ${!certificate_days[*]}; do

  # Don't renew certificates that expire in more than 15 days.
  if [ -e files/pki/certs/${hostname}.vagrant.local.crt ] && \
     openssl x509 -checkend $((3600*24*15)) -in files/pki/certs/${hostname}.vagrant.local.crt &> /dev/null && \
     openssl verify -CAfile files/pki/ca/Vagrant_Root_CA.crt -untrusted files/pki/ca/Vagrant_Intermediate_CA.crt \
       files/pki/certs/${hostname}.vagrant.local.crt &> /dev/null; then
    continue
  fi

  echo "Generating ${hostname}.vagrant.local"
  openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
    -keyout files/pki/certs/${hostname}.vagrant.local.key \
    -subj "/O=ansible_collections/OU=community.zabbix/CN=${hostname}.vagrant.local" -days ${certificate_days[$hostname]} \
    -CA files/pki/ca/Vagrant_Intermediate_CA.crt -CAkey files/pki/ca/Vagrant_Intermediate_CA.key \
    -extensions usr_cert \
      -addext 'keyUsage = critical, digitalSignature' \
      -addext 'extendedKeyUsage = serverAuth, clientAuth' \
      -addext "subjectAltName = DNS:${hostname}.vagrant.local" \
    -out files/pki/certs/${hostname}.vagrant.local.crt

done
