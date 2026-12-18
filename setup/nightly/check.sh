#!/usr/bin/env bash
# Sourced by the tests here. check NAME WANT GOT

check() {
  if [ "$2" != "$3" ]; then
    printf 'FAIL %s\nwant:\n%s\ngot:\n%s\n' "$1" "$2" "$3"
    exit 1
  fi
  echo "ok   $1"
}
