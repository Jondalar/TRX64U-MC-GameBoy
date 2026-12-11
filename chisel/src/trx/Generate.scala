// SPDX-License-Identifier: CERN-OHL-S-2.0
package trx

import _root_.circt.stage.ChiselStage

/** `Generate <top> <clock rate in Hz> <ChiselStage args...>`: the Verilog of one top (../generate.sh runs it). */
object Generate extends App {
  val top = args(0)
  val rate = args(1).toInt
  val gen = top match {
    case "gameboy" => () => new TrxGameboy(rate)
    case "gba" => () => new TrxGba(rate)
    case other => sys.error(s"Generate: no top $other")
  }
  ChiselStage.emitSystemVerilogFile(
    gen(),
    args.drop(2),
    firtoolOpts = Array(
      // plain Verilog that Vivado, Verilator, Icarus and yosys all read
      "--lowering-options=disallowLocalVariables,disallowPackedArrays,locationInfoStyle=none",
      "--disable-all-randomization",
    )
  )
}
