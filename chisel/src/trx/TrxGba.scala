// SPDX-License-Identifier: CERN-OHL-S-2.0
// The Game Boy Advance machine of Game Bub (../../gamebub/gba/, unchanged) with its emulated cartridge, as layer2_gba instantiates it.
// Wired as Game Bub's own SimGba.scala and HandheldGba.scala do.
package trx

import chisel3._
import lib.audio.AudioFilterChain
import lib.mem.{MemoryInterface, PipelineMemoryInterface}
import gba._
import gba.cart.emu.EmulatedCartridge
import gba.ppu.PpuOutput

/**
 * One clock: the machine's 16.78 MHz (16 x 1024 x 1024 Hz nominal; the cartridge clock counts it). The machine advances while `run` is
 * high and no memory is late: the cartridge (ROM, save) and EWRAM both hold the whole machine (`stalled`), as HandheldGba.scala does.
 *
 *  - `biosRom`: a synchronous read, the word one clock after `read` (Bios.scala); the 16 KiB lie outside (layer2's block RAM).
 *  - `ewram`: Game Bub's MemoryInterface, 128 Ki halfwords; `enable` is held until `done`; `dataWrite` only valid while requested.
 *  - `rom`: the emulated cartridge's PipelineMemoryInterface, halfword address of up to 32 MiB.
 *  - `backup`: the save memory, byte address of 128 KiB; the read data must stay until the next request.
 *  - `audio`: the APU's output through Game Bub's own filter chain to 16 bit at 48 kHz, held between the `valid` pulses.
 */
class TrxGba(clockRate: Int) extends Module {
  override def desiredName = "TrxGba"
  val io = IO(new Bundle {
    /** The machine runs (0: held, e.g. Freeze or the menu; the cartridge clock keeps counting) */
    val run = Input(Bool())
    val cartConfig = Input(new EmulatedCartridge.Config)
    /** The image's size in bytes - 1, as Game Bub's firmware writes it (b24: an image over 16 MiB, for the EEPROM's address decode) */
    val romSize = Input(UInt(25.W))
    /** Buttons, 1 = pressed */
    val keypad = Input(new Keypad.State)
    val ppu = Output(new PpuOutput)
    val audio = Output(new Bundle {
      val left = SInt(16.W)
      val right = SInt(16.W)
      val valid = Bool()
    })
    val biosRom = new BiosRomAccess
    val ewram = Flipped(new MemoryInterface(addressWidth = 17, dataWidth = 16))
    val rom = Flipped(new PipelineMemoryInterface(addressWidth = 24, dataWidth = 16))
    val backup = Flipped(new MemoryInterface(addressWidth = 17, dataWidth = 8))
    /** The cartridge clock (S-3511A): select 0 date, 1 status and time; BCD as Rtc.scala lays them out */
    val rtcDataSelect = Input(UInt(1.W))
    val rtcDataIn = Input(UInt(32.W))
    val rtcDataOut = Output(UInt(32.W))
    val rtcDataWrite = Input(Bool())
    /** A memory was late this clock: the machine is held */
    val stalled = Output(Bool())
    /** The machine's clock enable this clock */
    val enable = Output(Bool())
  })

  val gba = Module(new GBA)
  val cart = Module(new EmulatedCartridge)

  val stall = cart.io.stall || gba.io.ewramStall
  val enable = io.run && !stall
  gba.io.enable := enable
  gba.io.configGBPlayer := false.B
  gba.io.keypad := io.keypad
  io.ppu := gba.io.ppu
  io.biosRom <> gba.io.biosRom
  io.ewram <> gba.io.ewram
  // no link cable (spec D3): the lines idle as SimGba.scala ties them
  gba.io.link.in.si := false.B
  gba.io.link.in.so := true.B
  gba.io.link.in.sc := true.B
  gba.io.link.in.sd := true.B

  cart.io.config := io.cartConfig
  cart.io.romSize := io.romSize
  cart.io.interfaceEnable := enable
  // no sensors (spec D3): the accelerometer at rest as SimGba.scala, the gyroscope 0 as HandheldGba.scala resets it
  cart.io.imuAccelX := 0x3A0.U
  cart.io.imuAccelY := 0x3A0.U
  cart.io.imuGyroZ := 0.U
  cart.io.rtcDataSelect := io.rtcDataSelect
  cart.io.rtcDataIn := io.rtcDataIn
  cart.io.rtcDataWrite := io.rtcDataWrite
  io.rtcDataOut := cart.io.rtcDataOut
  gba.io.cartridge <> cart.io.interface
  io.rom <> cart.io.rom
  io.backup <> cart.io.backup

  io.stalled := stall
  io.enable := enable

  // as HandheldGba.scala: the 10-bit APU output shifted to 16 bit, CIC to ~4 x 48 kHz, FIR, interpolated to 48 kHz, DC blocker
  val audioFilter = Module(new AudioFilterChain(
    inputRateHz = clockRate,
    cicR = (clockRate.toFloat / (4 * 48000)).ceil.toInt,
    dataBits = 16,
    outputRateHz = 48000,
  ))
  val audioShift = audioFilter.dataBits - 10
  audioFilter.io.in(0) := gba.io.apu.left << audioShift
  audioFilter.io.in(1) := gba.io.apu.right << audioShift
  io.audio.left := audioFilter.io.out(0)
  io.audio.right := audioFilter.io.out(1)
  io.audio.valid := audioFilter.io.valid
}
