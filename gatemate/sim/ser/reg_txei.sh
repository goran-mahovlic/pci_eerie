#!/usr/bin/env bash
# TASK-6395 regression: tb_txei with TXEI_DLY=0 must show the cut (RESULT FAIL: the old path, kept as default)
# and with TXEI_DLY=1 the whole EIOS (RESULT PASS). Exit 0 = both as expected.
cd "$(dirname "$0")"
bash run_txei.sh 0 | tail -2; r0=${PIPESTATUS[0]}
bash run_txei.sh 1 | tail -2; r1=${PIPESTATUS[0]}
echo "reg_txei: TXEI_DLY=0 rc=$r0 (want 1, EIOS cut)  TXEI_DLY=1 rc=$r1 (want 0)"
[ "$r0" = 1 ] && [ "$r1" = 0 ] && echo "reg_txei PASS" || { echo "reg_txei FAIL"; exit 1; }
