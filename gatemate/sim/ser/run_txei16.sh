#!/usr/bin/env bash
# TASK-6395: tb_txei16 (eerie_ccs_phy16 W16, with Rate changes, own TX looped to RX on openSERDES_BFM): does the EIOS reach the line?
#   sim/ser/run_txei16.sh <TXEI_DLY 0|1>      prints the tb summary; exit 0 = RESULT PASS
set -euo pipefail
cd "$(dirname "$0")/../.."
R=$PWD; SBFM=$R/ext/openSERDES_BFM/1.gatemate/1.model; D=${1:-1}; CDR=${CDR:-FAST}
OSS=${OSS:-$(cd "$(dirname "$(command -v verilator)")/.." && pwd)}; export PATH=$OSS/bin:$PATH
O=$R/build/sim/txei16_d${D}_$CDR; mkdir -p "$O"
verilator --binary -sv --timing --timescale 1ns/1ps --top-module tb16 -Mdir $O/obj -j 8 \
  -Wno-fatal -Wno-WIDTH -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-UNOPTFLAT \
  +define+TXEI_DLY=$D ${XDEF:-} +define+CDR_MODEL=$CDR -I$R/rtl \
  $SBFM/ccfpga_serdes_pkg.sv $SBFM/ccfpga_serdes.BFM.sv $R/rtl/eerie_bufg.v $R/rtl/eerie_ccs_phy16.v $R/sim/ser/tb_txei16.sv \
  > $O/verilator.log 2>&1 || { tail -30 $O/verilator.log; exit 2; }
(cd $O && timeout ${SIM_TMO:-1800} obj/Vtb16) | tee $O/run.log | grep -E "cycle|TXEI_DLY=|RESULT"
grep -q "RESULT PASS" $O/run.log
