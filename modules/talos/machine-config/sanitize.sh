#!/usr/bin/env bash
# Redact secret material from a (multi-document) Talos machine configuration so
# it can be committed/diffed. Used as a Terraform `data.external` program.
#
# Protocol: reads a JSON object {"config": "<yaml>"} on stdin, redacts the YAML
# with yq, and prints {"sanitized": "<yaml>"} on stdout. The config is passed
# in-memory (no temp files).
#
# Requires: yq (mikefarah/yq v4), jq.
set -euo pipefail

query="$(cat)"

# Secret-bearing paths. yq applies across every document in the stream.
# The wildcard handles per-host registry auth at any key.
paths=(
  ".machine.ca"
  ".machine.token"
  ".machine.registries.config.*.auth"
  ".cluster.ca"
  ".cluster.aggregatorCA"
  ".cluster.serviceAccount"
  ".cluster.token"
  ".cluster.secret"
  ".cluster.aescbcEncryptionSecret"
  ".cluster.secretboxEncryptionSecret"
  ".cluster.etcd.ca"
)

# For each path: only touch documents where it exists (no null injection), and
# redact every scalar LEAF beneath it while preserving the key structure
# (e.g. ca.crt / ca.key stay as keys, only their values become REDACTED).
expr=""
for p in "${paths[@]}"; do
  clause="with(select(${p} != null); (${p} | .. | select(tag != \"!!map\" and tag != \"!!seq\")) = \"REDACTED\")"
  expr="${expr:+$expr | }${clause}"
done

sanitized="$(printf '%s' "$query" | jq -r '.config' | yq eval "$expr" -)"

jq -n --arg sanitized "$sanitized" '{"sanitized": $sanitized}'
