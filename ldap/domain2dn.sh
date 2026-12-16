#!/usr/bin/env bash
# Convert a domain name into an LDAP distinguished name
# Usage: ./domain2dn.sh ethernet.edu.et

DOMAIN="${1:-}"
if [ -z "$DOMAIN" ]; then
  read -r -p "Enter your domain name (e.g.: ethernet.edu.et): " DOMAIN
fi

IFS='.' read -r -a PARTS <<< "$DOMAIN"
DN=""
for dc in "${PARTS[@]}"; do
  [ -n "$DN" ] && DN+=","
  DN+="dc=$dc"
done

echo "$DN"
