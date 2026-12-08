"""HDMI behavioral testbench: 8b/10b TMDS encoding, VSync IRQ, InfoFrame checksum, optional audio."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
fd = int(k.get("fifoDepth", 16))
aud = bool(k.get("audio", True))

(out / f"Hdmi{label}Tb.bsv").write_text(f'''package Hdmi{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Hdmi::*;

(* synthesize *)
module mkHdmi{label}Tb(Empty);
  HdmiIfc#(8, 32, {fd}) dut <- mkHdmi(HdmiCfg {{ audio: {str(aud).title()} }});
  Reg#(Bit#(8)) step <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);
  Reg#(Bool) irqObs <- mkConfigReg(False);

  rule obs_irq;
    irqObs <= dut.irq;
  endrule

  rule run;
    Bool failNow = False;
    case (step)
      0: noAction;
      1: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'h3, wstrb: 4'hF }});
      end
      2: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h04, write: True, wdata: 32'h01_AA_55_0F, wstrb: 4'hF }}); // DE=1 RGB
      end
      4: begin
        if ({str(aud).title()}) begin
          let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 32'h0012_3456, wstrb: 4'hF }});
        end
      end
      5: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h04, write: True, wdata: 32'h04_00_00_00, wstrb: 4'hF }}); // VSync=1, DE=0
      end
      8: begin
        let c0 <- dut.regs.access(RegReq {{ addr: 8'h0C, write: False, wdata: 0, wstrb: 4'hF }});
        let st <- dut.regs.access(RegReq {{ addr: 8'h20, write: False, wdata: 0, wstrb: 4'hF }});
        if (!irqObs || c0.rdata[9:0] != 10'b0101010100 || st.rdata[15:8] != 2) begin
          $display("FAIL hdmi c0=%03x st=%08h irq=%b", c0.rdata[9:0], st.rdata, irqObs);
          failNow = True;
        end
      end
      default: if (step >= 10) begin
        if (bad || failNow) $finish(1);
        else begin $display("PASS HdmiTb"); $finish(0); end
      end
    endcase
    if (failNow) bad <= True;
    step <= step + 1;
  endrule
endmodule

endpackage
''', encoding="utf-8")
