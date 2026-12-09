#!/usr/bin/env bash
# TASK-6395 regression: tb_txei (W8 eerie_ccs_phy) and tb_txei16 (W16 eerie_ccs_phy16, with Rate changes 2.5 <-> 5.0)
# with TXEI_DLY=0 must show the cut (RESULT FAIL: the old path, kept as default) and with TXEI_DLY=1 the whole
# EIOS (RESULT PASS). Exit 0 = all as expected.
cd "$(dirname "$0")"; R=0
for t in run_txei.sh run_txei16.sh; do
  [ -f $t ] || continue
  bash $t 0 | tail -2; r0=${PIPESTATUS[0]}
  bash $t 1 | tail -2; r1=${PIPESTATUS[0]}
  echo "reg_txei $t: TXEI_DLY=0 rc=$r0 (want 1, EIOS cut)  TXEI_DLY=1 rc=$r1 (want 0)"
  [ "$r0" = 1 ] && [ "$r1" = 0 ] || R=1
done
[ $R = 0 ] && echo "reg_txei PASS" || { echo "reg_txei FAIL"; exit 1; }
