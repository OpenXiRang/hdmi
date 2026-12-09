package Hdmi;

import ConfigReg::*;
import RegIf::*;
import HdmiRegs::*;
import Tmds::*;

typedef struct {
  Bool audio;
} HdmiCfg;

interface HdmiIfc#(numeric type aw, numeric type dw, numeric type fifoDepth);
  interface RegIf#(aw, dw) regs;
  (* always_ready *) method Bool irq;
endinterface

module mkHdmi#(HdmiCfg cfg)(HdmiIfc#(aw, dw, fifoDepth))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw), Add#(_w0, 32, dw));

  HdmiRegsIfc#(aw, dw) r <- mkHdmiRegs;

  Integer nDepth = valueOf(fifoDepth);
  Reg#(Int#(6))  disp0R  <- mkConfigReg(0);
  Reg#(Int#(6))  disp1R  <- mkConfigReg(0);
  Reg#(Int#(6))  disp2R  <- mkConfigReg(0);
  Reg#(Bit#(10)) ch0R    <- mkConfigReg(0);
  Reg#(Bit#(10)) ch1R    <- mkConfigReg(0);
  Reg#(Bit#(10)) ch2R    <- mkConfigReg(0);
  Reg#(Bit#(8))  pixCntR <- mkConfigReg(0);
  Reg#(Bit#(8))  audCntR <- mkConfigReg(0);
  Reg#(Bool)     doneR   <- mkConfigReg(False);
  Reg#(Bool)     vsIrqR  <- mkConfigReg(False);

  Reg#(Bool)     rgbP[2] <- mkCReg(2, False);
  Reg#(Bit#(32)) rgbV[2] <- mkCReg(2, 0);
  Reg#(Bool)     audP[2] <- mkCReg(2, False);

  Bit#(8) infoCsum = hdmiInfoCsum(r.info_hdr);

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(16) nd16 = fromInteger(nDepth);
    r.arch_id_in(32'h0600_006C);
    r.cap_in({ 15'b0, pack(cfg.audio), nd16 });
    r.version_in(32'h0001_0000);
    r.tmds_ch0_in(zeroExtend(ch0R));
    r.tmds_ch1_in(zeroExtend(ch1R));
    r.tmds_ch2_in(zeroExtend(ch2R));
    r.info_pkt_in({ infoCsum, r.info_hdr[23:0] });
    r.sts_in({ 8'b0, audCntR, pixCntR, 6'b0, pack(vsIrqR), pack(doneR) });
  endrule

  rule step_hdmi;
    if (r.ctrl[2] == 1'b1) begin
      pixCntR <= 0;
      audCntR <= 0;
      vsIrqR  <= False;
      doneR   <= False;
    end else begin
      if (rgbP[0]) begin
        rgbP[0] <= False;
        Bit#(32) v = rgbV[0];
        Bool de = (v[24] == 1'b1);
        Bit#(2) sync0 = v[26:25];
        let e0 = tmdsEncode(v[7:0],   sync0, de, disp0R);
        let e1 = tmdsEncode(v[15:8],  2'b00, de, disp1R);
        let e2 = tmdsEncode(v[23:16], 2'b00, de, disp2R);
        ch0R   <= tpl_1(e0); disp0R <= tpl_2(e0);
        ch1R   <= tpl_1(e1); disp1R <= tpl_2(e1);
        ch2R   <= tpl_1(e2); disp2R <= tpl_2(e2);
        pixCntR <= pixCntR + 1;
        if (v[26] == 1'b1) vsIrqR <= True;
        doneR <= True;
      end
      if (cfg.audio && audP[0]) begin
        audP[0] <= False;
        audCntR <= audCntR + 1;
      end
    end
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(8) a = truncate(req.addr);
      if (req.write && r.ctrl[0] == 1'b1) begin
        if (a == 8'h04) begin
          rgbP[1] <= True;
          rgbV[1] <= truncate(req.wdata);
        end else if (a == 8'h08 && cfg.audio) begin
          audP[1] <= True;
        end
      end
      let rsp <- r.regs.access(req);
      return rsp;
    endmethod
  endinterface

  method Bool irq = vsIrqR && (r.ctrl[1] == 1'b1);
endmodule

endpackage
