#!/usr/bin/env python3
"""Espelho em Python do parser e da fila Swift, com testes nomeados.

Limitação honesta: valida a lógica contra casos construídos e o pacote
capturado. NÃO prova aceitação pelo C30, não compila o Swift e não
identifica o componente do valor 90.
"""
import struct

def frame(vendor, command, payload=b""):
    return bytes([0xFF, 0x04, 0x00, len(payload)]) + struct.pack(">HH", vendor, command) + payload

class Parser:
    def __init__(self): self.buffer = bytearray()
    def _discard_invalid(self, reason):
        nxt = self.buffer.find(0xFF, 1)
        if nxt > 0:
            discarded = bytes(self.buffer[:nxt]); del self.buffer[:nxt]
        else:
            discarded = bytes(self.buffer); self.buffer.clear()
        return [("unknown", discarded, reason)]
    def append(self, data):
        self.buffer += data
        events = []
        if len(self.buffer) > 512:
            events.append(("unknown", bytes(self.buffer), "limite")); self.buffer.clear(); return events
        while self.buffer:
            if self.buffer[0] != 0xFF:
                nxt = self.buffer.find(0xFF)
                if nxt > 0:
                    events.append(("unknown", bytes(self.buffer[:nxt]), "sem cabecalho")); del self.buffer[:nxt]; continue
                events.append(("unknown", bytes(self.buffer), "sem cabecalho")); self.buffer.clear(); break
            if len(self.buffer) >= 2 and self.buffer[1] not in (0x03, 0x04):
                events += self._discard_invalid("segundo byte"); continue
            if len(self.buffer) >= 3 and self.buffer[2] != 0x00:
                events += self._discard_invalid("terceiro byte"); continue
            if len(self.buffer) < 8: break
            total = 8 + self.buffer[3]
            if total > 512:
                events += self._discard_invalid("comprimento"); continue
            if len(self.buffer) < total: break
            raw = bytes(self.buffer[:total]); del self.buffer[:total]
            vendor, command = struct.unpack(">HH", raw[4:8])
            events.append(("packet", vendor, command, raw[8:]))
        return events

class Queue:
    def __init__(self):
        self.pending=[]; self.current=None; self.phase="idle"; self.stale=0
    def enqueue(self,item): self.pending.append(item)
    def start_next(self):
        if self.current or not self.pending: return None
        self.current=self.pending.pop(0); self.phase="writing"; return self.current
    def write_callback(self, uuid, expected, error=None):
        if uuid != expected: return "ignoredWrongCharacteristic"
        if self.stale>0: self.stale-=1; return "ignoredStale"
        if not self.current or self.phase!="writing": return "ignoredNoPendingWrite"
        if error:
            item=self.current; self.current=None; self.phase="idle"; return ("failed",item)
        if len(self.current) > 2 and not self.current[2]:
            # SET sem ACK esperado (modo ANC): escrita encerra o item;
            # confirmacao vem da releitura GET seguinte.
            item=self.current; self.current=None; self.phase="idle"; return ("accepted",item)
        self.phase="awaitingReply"; return ("accepted",self.current)
    def write_timeout(self):
        if not self.current or self.phase!="writing": return None
        item=self.current; self.current=None; self.phase="idle"; self.stale+=1; return item
    def reply(self, command, vendor=0x000A, uuid="1102", expected_uuid="1102"):
        if uuid.upper() != expected_uuid.upper(): return None
        if not self.current or self.phase!="awaitingReply": return None
        if vendor != 0x000A: return None
        if command != (self.current[1]|0x8000): return None
        item=self.current; self.current=None; self.phase="idle"; return item
    def reply_timeout(self):
        if not self.current or self.phase!="awaitingReply": return None
        item=self.current; self.current=None; self.phase="idle"; return item
    def cancel_all(self, disconnected=False):
        if not disconnected and self.current and self.phase=="writing": self.stale+=1
        self.pending=[]; self.current=None; self.phase="idle"
    def begin_new_session(self):
        self.pending=[]; self.current=None; self.phase="idle"; self.stale=0

CAPTURED = bytes.fromhex("FF040002000A8307005A")
W = "1101"
tests = []
def test(name):
    def deco(fn): tests.append((name,fn)); return fn
    return deco

@test("parser: pacote valido capturado")
def _(): assert Parser().append(CAPTURED)==[("packet",0x000A,0x8307,bytes([0,0x5A]))]
@test("parser: fragmentado")
def _():
    p=Parser(); assert p.append(b"\xff")==[]; assert p.append(bytes.fromhex("040002"))==[]
    assert p.append(bytes.fromhex("000A8307005A"))[0][2]==0x8307
@test("parser: concatenados")
def _(): assert len(Parser().append(CAPTURED+CAPTURED))==2
@test("parser: cabecalho invalido primeiro byte")
def _(): assert Parser().append(b"\x01\x02")[0][0]=="unknown"
@test("parser: FF com segundo byte incorreto")
def _():
    e=Parser().append(bytes.fromhex("FF050000000A8307")); assert e[0][0]=="unknown" and "segundo" in e[0][2]
@test("parser: FF com terceiro byte incorreto")
def _():
    e=Parser().append(bytes.fromhex("FF040100000A8307")); assert e[0][0]=="unknown" and "terceiro" in e[0][2]
@test("parser: payload menor que declarado espera")
def _():
    p=Parser(); assert p.append(bytes.fromhex("FF040004000A830700"))==[] and len(p.buffer)==9
@test("parser: payload maior que declarado nao some")
def _():
    e=Parser().append(bytes.fromhex("FF040000000A8306AABB"))
    assert e[0][0]=="packet" and e[1]==("unknown",b"\xaa\xbb","sem cabecalho")
@test("parser: incompleto fica no buffer")
def _():
    p=Parser(); assert p.append(bytes.fromhex("FF04000200"))==[] and len(p.buffer)==5
@test("parser: buffer acima do limite")
def _():
    p=Parser(); assert p.append(b"\xff"*600)[0][0]=="unknown" and not p.buffer
@test("parser: dados desconhecidos preservados")
def _(): assert Parser().append(b"\x10\x20")[0][1]==b"\x10\x20"
@test("parser: ressincroniza apos cabecalho invalido")
def _():
    e=Parser().append(b"\xff\x09\x09"+CAPTURED); assert e[0][0]=="unknown" and e[1][0]=="packet"
@test("fila: fluxo normal escrita depois resposta")
def _():
    q=Queue(); q.enqueue(("a",0x0307)); assert q.start_next()==("a",0x0307)
    assert q.reply(0x8307) is None
    assert q.write_callback(W,W)[0]=="accepted"; assert q.reply(0x8307)==("a",0x0307)
@test("fila: erro de escrita libera proximo")
def _():
    q=Queue(); q.enqueue(("a",0x0306)); q.enqueue(("b",0x0307)); q.start_next()
    assert q.write_callback(W,W,"falha")[0]=="failed"; assert q.start_next()==("b",0x0307)
@test("fila: timeout de resposta so apos escrita")
def _():
    q=Queue(); q.enqueue(("a",0x0306)); q.start_next(); assert q.reply_timeout() is None
    q.write_callback(W,W); assert q.reply_timeout()==("a",0x0306)
@test("fila: resposta fora de ordem ignorada")
def _():
    q=Queue(); q.enqueue(("a",0x0306)); q.start_next(); q.write_callback(W,W)
    assert q.reply(0x8307) is None and q.phase=="awaitingReply"
@test("fila: desconexao durante envio e callback atrasado")
def _():
    q=Queue(); q.enqueue(("a",0x0306)); q.start_next(); q.cancel_all()
    q.enqueue(("b",0x0307)); q.start_next()
    assert q.write_callback(W,W)=="ignoredStale" and q.phase=="writing"
    assert q.write_callback(W,W)[0]=="accepted"
@test("fila: timeout de escrita e callback atrasado")
def _():
    q=Queue(); q.enqueue(("a",0x0306)); q.enqueue(("b",0x0307)); q.start_next()
    assert q.write_timeout()==("a",0x0306); assert q.start_next()==("b",0x0307)
    assert q.write_callback(W,W)=="ignoredStale"
@test("fila: callback de outra caracteristica ignorado")
def _():
    q=Queue(); q.enqueue(("a",0x0306)); q.start_next()
    assert q.write_callback("FF15",W)=="ignoredWrongCharacteristic" and q.phase=="writing"
@test("fila: proximo so depois da conclusao")
def _():
    q=Queue(); q.enqueue(("a",0x0306)); q.enqueue(("b",0x0307))
    assert q.start_next()[0]=="a" and q.start_next() is None
    q.write_callback(W,W); assert q.start_next() is None
    q.reply(0x8306); assert q.start_next()[0]=="b"
@test("fila: cancelamento aguardando resposta")
def _():
    q=Queue(); q.enqueue(("a",0x0306)); q.start_next(); q.write_callback(W,W); q.cancel_all()
    assert q.reply(0x8306) is None and q.current is None

@test("fila: reconexao sem callback antigo aceita confirmacao legitima")
def _():
    q=Queue(); q.enqueue(("a",0x0306)); q.start_next(); q.write_timeout()
    assert q.stale==1
    q.begin_new_session(); assert q.stale==0
    q.enqueue(("b",0x0307)); q.start_next()
    assert q.write_callback(W,W)[0]=="accepted"
@test("fila: cancelamento por desconexao nao espera callback atrasado")
def _():
    q=Queue(); q.enqueue(("a",0x0306)); q.start_next(); q.cancel_all(disconnected=True)
    assert q.stale==0
    q.enqueue(("b",0x0307)); q.start_next(); assert q.write_callback(W,W)[0]=="accepted"
@test("fila: resposta com vendor errado ignorada")
def _():
    q=Queue(); q.enqueue(("a",0x0306)); q.start_next(); q.write_callback(W,W)
    assert q.reply(0x8306, vendor=0x001D) is None and q.phase=="awaitingReply"
@test("fila: resposta de caracteristica errada ignorada")
def _():
    q=Queue(); q.enqueue(("a",0x0306)); q.start_next(); q.write_callback(W,W)
    assert q.reply(0x8306, uuid="FF14") is None and q.phase=="awaitingReply"
@test("frame: leitura 0307")
def _(): assert frame(0x000A,0x0307).hex().upper()=="FF040000000A0307"


# Espelho do mapeamento somente leitura (ReadOnlyState.swift), contra os
# payloads reais capturados no C30 em 2026-12-09.
def firmware_text(payload):
    if not payload or any(b < 0x20 or b >= 0x7F for b in payload): return None
    return payload.decode("ascii")
def percent(payload):
    return payload[1] if len(payload) == 2 and payload[1] <= 100 else None
def pair_list(payload):
    # Lista com cabecalho 00 quando payload impar (cenas/gestos).
    if len(payload) % 2:
        if not payload or payload[0] != 0: return None
        payload = payload[1:]
    return payload or None
def anc_scenes(payload):
    payload = pair_list(payload)
    if not payload: return None
    return [(payload[i], payload[i+1] != 0) for i in range(0, len(payload), 2)]
def custom_keys(payload):
    payload = pair_list(payload)
    if not payload: return None
    return [(payload[i], payload[i+1]) for i in range(0, len(payload), 2)]
def eq_label(hz):
    if hz < 1000: return str(hz)
    khz = hz / 1000
    return f"{int(khz)}K" if khz == int(khz) else f"{khz:.1f}K"

@test("leitura: firmware ASCII confirmado")
def _():
    assert firmware_text(b"S22_20251209_v0.7.5") == "S22_20251209_v0.7.5"
    assert firmware_text(bytes([0, 100])) is None and firmware_text(b"") is None
@test("leitura: percentuais bateria/estojo/avisos")
def _():
    assert percent(bytes([0, 0x64])) == 100
    assert percent(bytes([0, 0x1E])) == 30
    assert percent(bytes([0, 0x2D])) == 45
    assert percent(bytes([0, 0x65])) is None and percent(bytes([0])) is None
@test("leitura: cenas ANC codigos brutos")
def _():
    assert anc_scenes(bytes.fromhex("1200130014001101")) == [(0x12, False), (0x13, False), (0x14, False), (0x11, True)]
    assert anc_scenes(bytes([0x11])) is None
@test("eq: rotulos das bandas")
def _():
    assert [eq_label(hz) for hz in (20,160,300,800,1800,2800,5000,8000,16000)] == ["20","160","300","800","1.8K","2.8K","5K","8K","16K"]

# v0.2.5: SET de modo ANC. Valores 0/1/2 confirmados por diferencial no
# hardware (2026-12-10); frame FF 04 00 [len] [vendor] [cmd] [payload].
ANC_LABELS = {0: "Normal (confirmed)", 1: "ANC (confirmed)", 2: "Transparency (confirmed)"}
def anc_mode_label(payload):
    if len(payload) != 2: return None
    return ANC_LABELS.get(payload[1], f"Raw code {payload[1]:02X}")

@test("anc: frame SET 0311 para 0/1/2")
def _():
    assert frame(0x000A, 0x0311, bytes([0])).hex().upper() == "FF040001000A031100"
    assert frame(0x000A, 0x0311, bytes([1])).hex().upper() == "FF040001000A031101"
    assert frame(0x000A, 0x0311, bytes([2])).hex().upper() == "FF040001000A031102"
@test("anc: rotulos confirmados por diferencial")
def _():
    assert anc_mode_label(bytes([0,0])) == "Normal (confirmed)"
    assert anc_mode_label(bytes([0,1])) == "ANC (confirmed)"
    assert anc_mode_label(bytes([0,2])) == "Transparency (confirmed)"
    assert "Raw code 03" in anc_mode_label(bytes([0,3]))
    assert anc_mode_label(b"") is None
# v0.2.6: frames de EQ 0E02 vendor 001D. Payload [9, indice, master
# -4.5x60 s16BE, Hzx3 u16BE, (base+ajuste)x60 s16BE, Qx4096 truncado].
EQ_BANDS = [(20,1.5,-10.0),(160,1.4,-8.0),(300,0.8,-5.0),(800,1.0,-3.0),
            (1800,1.5,3.1),(2800,1.5,3.0),(5000,1.0,-4.0),(8000,1.2,4.0),
            (16000,0.5,4.0)]
def eq_frame(index, offset):
    hz,q,base = EQ_BANDS[index]
    offset = max(-6.0, min(6.0, round(offset/0.5)*0.5))
    payload = bytes([9, index+1]) + struct.pack(">hHhH", round(-4.5*60),
        hz*3, round((base+offset)*60), int(q*4096))
    return frame(0x001D, 0x0E02, payload)

@test("eq: curva em zero reproduz frames Classic da gravacao oficial S22")
def _():
    expected = ["0901fef2003cfda81800","0902fef201e0fe201666",
        "0903fef20384fed40ccc","0904fef20960ff4c1000",
        "0905fef2151800ba1800","0906fef220d000b41800",
        "0907fef23a98ff101000","0908fef25dc000f01333",
        "0909fef2bb8000f00800"]
    for i, payload in enumerate(expected):
        assert eq_frame(i, 0).hex() == "ff04000a001d0e02" + payload, i
@test("eq: ajuste somado a base, ganhos negativos e 16k")
def _():
    assert eq_frame(0, 6).hex() == "ff04000a001d0e020901fef2003cff101800"
    assert eq_frame(8, -6).hex() == "ff04000a001d0e020909fef2bb80ff880800"
    assert eq_frame(8, -99) == eq_frame(8, -6)

@test("fila: SET sem ACK conclui na escrita e libera releitura")
def _():
    q=Queue(); q.enqueue(("anc-mode-set",0x0311,False)); q.enqueue(("anc-mode-confirm",0x0310))
    assert q.start_next()[0]=="anc-mode-set"
    assert q.write_callback(W,W)[0]=="accepted"
    assert q.start_next()[0]=="anc-mode-confirm"


# v0.2.7: espelho do BatteryMonitor.swift. Aceitacao estrita e
# frescor honesto; invalido nunca apaga leitura boa.
BATTERY_COMPONENTS = {0x8306: "left", 0x8307: "right", 0x8323: "case"}
class BatteryMonitor:
    STALE_AFTER = 180
    def __init__(self, clock):
        self.clock = clock; self.session = 0; self.connected = False
        self.readings = {c: {"percent": None, "updated": None, "source": None,
                             "availability": "unknown", "session": None}
                         for c in ("left", "right", "case")}
    def reading(self, component):
        r = dict(self.readings[component])
        if (r["availability"] == "confirmed" and r["updated"] is not None
                and self.clock() - r["updated"] > self.STALE_AFTER):
            r["availability"] = "stale"
        return r
    def begin_session(self):
        self.session += 1; self.connected = True
        for r in self.readings.values():
            if r["percent"] is not None: r["availability"] = "stale"
            elif r["availability"] == "unavailable": r["availability"] = "unknown"
    def end_session(self):
        if not self.connected: return
        self.connected = False; self.session += 1
        for r in self.readings.values():
            if r["percent"] is not None: r["availability"] = "stale"
    def ingest(self, command, payload, vendor=0x000A, uuid="1102",
               expected_uuid="1102", source="periodic", session=None, date=None):
        component = BATTERY_COMPONENTS.get(command)
        if component is None: return ("notBattery",)
        if session is None: session = self.session
        if not self.connected or session != self.session:
            return ("rejected", component, "sessao antiga")
        if vendor != 0x000A: return ("rejected", component, "vendor")
        if uuid.upper() != expected_uuid.upper():
            return ("rejected", component, "caracteristica")
        if len(payload) != 2: return ("rejected", component, "payload")
        if payload[0] > 2: return ("rejected", component, "status")
        if payload[1] == 0xFF: return ("rejected", component, "desconhecido")
        if payload[1] > 100: return ("rejected", component, "percentual")
        now = self.clock() if date is None else date
        updated = self.readings[component]["updated"]
        if updated is not None and now < updated:
            return ("rejected", component, "fora de ordem")
        self.readings[component] = {"percent": payload[1], "updated": now,
            "source": source, "availability": "confirmed", "session": self.session}
        return ("accepted", component, payload[1])
    def mark_read_failed(self, component, session=None):
        if session is None: session = self.session
        if not self.connected or session != self.session: return
        r = self.readings[component]
        if r["session"] != self.session: r["availability"] = "unavailable"

def _battery_monitor():
    state = {"now": 1_000_000.0}
    m = BatteryMonitor(clock=lambda: state["now"]); m.begin_session()
    return m, state

@test("bateria: aceita 0/100 e estojo 30 confirmado")
def _():
    m, _ = _battery_monitor()
    assert m.ingest(0x8306, bytes([0, 0])) == ("accepted", "left", 0)
    assert m.ingest(0x8323, bytes([0, 0x1E])) == ("accepted", "case", 30)
    assert m.reading("case")["availability"] == "confirmed"
@test("bateria: rejeita 101 e payload 1/3 bytes")
def _():
    m, _ = _battery_monitor()
    assert m.ingest(0x8306, bytes([0, 101]))[0] == "rejected"
    assert m.ingest(0x8306, bytes([0]))[0] == "rejected"
    assert m.ingest(0x8306, bytes([0, 50, 0]))[0] == "rejected"
    assert m.reading("left")["percent"] is None
@test("bateria: status 01/02 ignorado, 03 e FF rejeitados, vendor/caracteristica errados")
def _():
    m, _ = _battery_monitor()
    assert m.ingest(0x8306, bytes([1, 90])) == ("accepted", "left", 90)
    assert m.ingest(0x8306, bytes([2, 80])) == ("accepted", "left", 80)
    assert m.ingest(0x8306, bytes([3, 90]))[0] == "rejected"
    assert m.ingest(0x8306, bytes([0, 0xFF]))[0] == "rejected"
    assert m.reading("left")["percent"] == 80
    assert m.ingest(0x8306, bytes([0, 90]), vendor=0x001D)[0] == "rejected"
    assert m.ingest(0x8306, bytes([0, 90]), uuid="FF14")[0] == "rejected"
    assert m.ingest(0x8310, bytes([0, 1])) == ("notBattery",)
@test("bateria: invalido preserva leitura boa")
def _():
    m, _ = _battery_monitor()
    m.ingest(0x8306, bytes([0, 80])); m.ingest(0x8306, bytes([0, 200]))
    assert m.reading("left")["percent"] == 80
@test("bateria: ausente unknown, timeout unavailable, estojo sem numero")
def _():
    m, _ = _battery_monitor()
    assert m.reading("case")["availability"] == "unknown"
    m.mark_read_failed("case")
    r = m.reading("case")
    assert r["availability"] == "unavailable" and r["percent"] is None
@test("bateria: repetida atualiza horario, fora de ordem rejeitada")
def _():
    m, state = _battery_monitor()
    m.ingest(0x8306, bytes([0, 80])); state["now"] += 60
    m.ingest(0x8306, bytes([0, 80]))
    assert m.reading("left")["updated"] == state["now"]
    assert m.ingest(0x8306, bytes([0, 70]), date=state["now"] - 30)[0] == "rejected"
@test("bateria: sessao antiga descartada")
def _():
    m, _ = _battery_monitor(); old = m.session
    m.end_session(); m.begin_session()
    assert m.ingest(0x8306, bytes([0, 55]), session=old)[0] == "rejected"
@test("bateria: desconectar stale, reconectar stale ate nova leitura")
def _():
    m, _ = _battery_monitor()
    m.ingest(0x8306, bytes([0, 80])); m.end_session()
    assert m.reading("left")["availability"] == "stale"
    m.begin_session(); assert m.reading("left")["availability"] == "stale"
    m.ingest(0x8306, bytes([0, 79]))
    assert m.reading("left")["availability"] == "confirmed"
@test("bateria: stale por relogio apos 3 minutos")
def _():
    m, state = _battery_monitor()
    m.ingest(0x8306, bytes([0, 80])); state["now"] += 181
    assert m.reading("left")["availability"] == "stale"
@test("bateria: espontanea valida aceita com fonte")
def _():
    m, _ = _battery_monitor()
    assert m.ingest(0x8307, bytes([0, 64]), source="spontaneous") == ("accepted", "right", 64)
    assert m.reading("right")["source"] == "spontaneous"


# v0.2.8: controles liberados (SET documentado, releitura confirma).
def scalar_confirmed(payload, target):
    return len(payload) == 2 and payload[1] == target
def scene_confirmed(payload, target):
    scenes = anc_scenes(payload)
    return bool(scenes) and any(code == target and active for code, active in scenes)

@test("controles: frames toque/volume/cena")
def _():
    assert frame(0x000A, 0x0313, bytes([1])).hex().upper() == "FF040001000A031301"
    assert frame(0x000A, 0x0313, bytes([0])).hex().upper() == "FF040001000A031300"
    assert frame(0x000A, 0x0320, bytes([45])).hex().upper() == "FF040001000A03202D"
    assert frame(0x000A, 0x0325, bytes([0x14])).hex().upper() == "FF040001000A032514"
@test("controles: confirmacao so pelo valor alvo na releitura")
def _():
    assert scalar_confirmed(bytes([0,1]), 1)
    assert not scalar_confirmed(bytes([0,0]), 1)
    assert not scalar_confirmed(bytes([1]), 1)
    payload = bytes.fromhex("1200130014011100")
    assert scene_confirmed(payload, 0x14)
    assert not scene_confirmed(payload, 0x11)
    assert not scene_confirmed(bytes([0x14]), 0x14)


# v0.4.0: presets oficiais S22 (curva completa), gestos, Adaptive,
# parser FF03, listas com cabecalho 00 e advertisement redigido.
EQ_PRESETS = {'Classic': [(20, 1.5, -10), (160, 1.4, -8), (300, 0.8, -5), (800, 1, -3), (1800, 1.5, 3.1), (2800, 1.5, 3), (5000, 1, -4), (8000, 1.2, 4), (16000, 0.5, 4)], 'Bass boost': [(50, 1, 2), (160, 1.4, -6), (300, 0.8, -4), (800, 1, -2), (1800, 1.5, 3.1), (2800, 1.5, 3), (5000, 1, -4), (8000, 1.2, 4), (16000, 0.5, 4)], 'Bass reduction': [(20, 0.9, -13), (160, 1.4, -11), (300, 0.8, -6), (800, 1, -4), (1800, 1.5, 3.1), (2800, 1.5, 3), (5000, 1, -4), (8000, 1.2, 4), (16000, 0.5, 4)], 'Treble enhancement': [(20, 1.5, -10), (160, 1.4, -8), (300, 0.8, -5), (800, 1, -3), (1800, 1.5, 3.1), (2800, 1.5, 4), (5000, 1, -1), (8000, 1.2, 6), (16000, 0.5, 5)], 'Electronic': [(50, 1, 1), (160, 1.4, -6.5), (300, 0.8, -4), (800, 1, -3), (1800, 1.5, 4), (2800, 1.5, 5), (5000, 1, -3), (8000, 1.2, 5), (16000, 0.5, 4)], 'Popular': [(20, 1, -12), (160, 1.4, -6), (300, 0.8, -3), (800, 1, -2), (1800, 1.5, 3), (2800, 1.5, 3), (5000, 1, -2), (8000, 1.2, 4), (16000, 0.5, 4)], 'Classical Music': [(50, 0.9, 3), (160, 1.4, -6), (300, 0.8, -3), (800, 1, -3), (1800, 1.5, 1), (2800, 1.5, 2), (5000, 1, -5), (8000, 1.2, 3), (16000, 0.5, 3)], 'Rock&roll': [(50, 1, 2), (160, 1.4, -5), (300, 0.8, -3), (800, 1, -4), (1800, 1.5, 3.5), (2800, 1.5, 3), (5000, 1, -1), (8000, 1.2, 5), (16000, 0.5, 6)], 'Folk': [(20, 1.5, -15), (160, 1.4, -6), (300, 0.8, -5), (800, 1, -2), (1800, 1.5, 3.5), (2800, 1.5, 5), (5000, 1, -4), (8000, 1.2, 1), (16000, 0.5, 2)], 'Book Whisper': [(20, 0.5, -18), (160, 1, -18), (300, 0.8, -2), (800, 1, 2), (1800, 1.5, 1), (2800, 1.5, 2), (5000, 1, 3), (8000, 1.2, 2), (16000, 0.8, -14)], 'HIFI': [(20, 2, -5), (160, 1.4, -8), (300, 0.8, -7), (800, 1, -1), (1800, 1.5, 4.5), (2800, 1.5, 4), (5000, 1, -3), (8000, 1.2, 4), (16000, 0.5, 5.5)], 'ACG': [(50, 0.9, 2), (160, 1.4, -4), (300, 0.8, -5), (800, 1, -5), (1800, 1.5, 4), (2800, 1.5, 5), (5000, 1, -2), (8000, 1.2, 4), (16000, 0.5, 3)]}
def eq_preset_frame(preset_name, index, offset):
    hz, q, gain = EQ_PRESETS[preset_name][index]
    offset = max(-6.0, min(6.0, round(offset/0.5)*0.5))
    payload = bytes([9, index+1]) + struct.pack(">hHhH", round(-4.5*60),
        hz*3, round((gain+offset)*60), int(q*4096))
    return frame(0x001D, 0x0E02, payload)

def redacted_manufacturer(data):
    h = 0x811C9DC5
    for b in data:
        h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF
    if len(data) < 13 or data[2] != 0x53:
        return f"manufacturer data: {len(data)} bytes, so comprimento + hash {h:08X}"
    prefix = " ".join(f"{b:02X}" for b in data[:7])
    return f"manufacturer data: {len(data)} bytes, prefixo {prefix}, endereco omitido, hash {h:08X}"

@test("parser: aceita FF03 alem de FF04")
def _():
    e = Parser().append(bytes.fromhex("FF030002000A8307005A"))
    assert e == [("packet", 0x000A, 0x8307, bytes([0, 0x5A]))]
@test("lista: cabecalho 00 com payload impar (cenas/gestos)")
def _():
    assert anc_scenes(bytes.fromhex("001200130014001101")) == [(0x12,False),(0x13,False),(0x14,False),(0x11,True)]
    assert anc_scenes(bytes.fromhex("120011")) is None
    assert custom_keys(bytes.fromhex("0001020201")) == [(1,2),(2,1)]
@test("gestos: pares S22 sem status byte")
def _():
    pairs = custom_keys(bytes.fromhex("01020201030704030504060807050806"))
    assert len(pairs) == 8 and pairs[0] == (1,2) and pairs[-1] == (8,6)
@test("eq: 12 presets oficiais, Bass boost move banda 1")
def _():
    assert list(EQ_PRESETS) == ["Classic","Bass boost","Bass reduction",
        "Treble enhancement","Electronic","Popular","Classical Music",
        "Rock&roll","Folk","Book Whisper","HIFI","ACG"]
    assert all(len(v) == 9 for v in EQ_PRESETS.values())
    assert eq_preset_frame("Bass boost", 0, 0).hex() == "ff04000a001d0e020901fef2009600781000"
    assert eq_preset_frame("Bass boost", 0, 1).hex() == "ff04000a001d0e020901fef2009600b41000"
    assert eq_preset_frame("Classic", 0, 0) == eq_frame(0, 0)
@test("adaptive: frames 0365 e cena 11")
def _():
    assert frame(0x000A, 0x0365, bytes([1])).hex().upper() == "FF040001000A036501"
    assert frame(0x000A, 0x0365, bytes([0])).hex().upper() == "FF040001000A036500"
    assert frame(0x000A, 0x0325, bytes([0x11])).hex().upper() == "FF040001000A032511"
@test("advertisement: redacao omite endereco")
def _():
    data = bytes([0x0E,0x00,0x53,0x16,0x46,0x46,0x1E,0xAA,0xBB,0xCC,0xDD,0xEE,0xFF,0x00]) + b"0.7.5"
    text = redacted_manufacturer(data)
    assert "endereco omitido" in text and "0E 00 53 16 46 46 1E" in text
    for leaked in ("AA","BB","CC","DD","EE","FF"):
        assert leaked not in text
    assert "01 02 03" not in redacted_manufacturer(bytes([1,2,3]))


# v0.5.0: faixas de cor da bateria e visibilidade (espelho puro).
def battery_band(percent):
    if percent is None or not (0 <= percent <= 100):
        return None
    if percent >= 70:
        return "green"
    if percent >= 20:
        return "yellow"
    return "red"

def shows_scene(mode):
    return mode == "anc"

@test("bateria: faixas de cor 70/69/20/19")
def _():
    assert battery_band(100) == "green" and battery_band(70) == "green"
    assert battery_band(69) == "yellow" and battery_band(20) == "yellow"
    assert battery_band(19) == "red" and battery_band(0) == "red"
    assert battery_band(None) is None and battery_band(101) is None
@test("visibilidade: conteudo so conectado, cena so no ANC")
def _():
    assert shows_scene("anc")
    assert not shows_scene("normal") and not shows_scene("transparency")
    assert not shows_scene(None)



# v0.6.0: widget snapshot, alerta bateria baixa, curva EQ, reconexao.
def snapshot_stale(updated_at, now, stale_after=15 * 60):
    return updated_at is None or (now - updated_at) > stale_after

def valid_percent(percent):
    return percent if percent is not None and 0 <= percent <= 100 else None

@test("widget: retrato desatualizado e percentual invalido")
def _():
    assert not snapshot_stale(1000, 1060)
    assert snapshot_stale(1000, 1000 + 16 * 60)
    assert snapshot_stale(None, 1000)
    assert valid_percent(101) is None and valid_percent(-1) is None
    assert valid_percent(100) == 100 and valid_percent(None) is None

class LowBattery:
    def __init__(self):
        self.notified = set()
    def evaluate(self, component, percent):
        if percent is None or not (0 <= percent <= 100):
            return False
        if percent > 25:
            self.notified.discard(component)
            return False
        if percent >= 20 or component in self.notified:
            return False
        self.notified.add(component)
        return True

@test("bateria baixa: uma vez por componente, rearma acima de 25")
def _():
    state = LowBattery()
    assert not state.evaluate("Left", 20)
    assert state.evaluate("Left", 19)
    assert not state.evaluate("Left", 10)
    assert not state.evaluate("Left", 25)
    assert not state.evaluate("Left", 19)
    assert not state.evaluate("Left", 26)
    assert state.evaluate("Left", 19)
    assert state.evaluate("Case", 5)
    assert not state.evaluate("Right", None)

def effective_gains(base, offsets):
    return [b + (offsets[i] if i < len(offsets) else 0)
            for i, b in enumerate(base)]

def y_fraction(gain, lo=-18.0, hi=12.0):
    clamped = min(hi, max(lo, gain))
    return (hi - clamped) / (hi - lo)

@test("eq: ganhos efetivos do grafico e eixo 0dB")
def _():
    assert effective_gains([-10, 3.1, 4], [6, -0.5]) == [-4, 2.6, 4]
    assert abs(y_fraction(12)) < 0.001
    assert abs(y_fraction(-18) - 1) < 0.001
    assert abs(y_fraction(0) - 0.4) < 0.001
    assert y_fraction(30) == 0 and y_fraction(-30) == 1

def should_auto_reconnect(known, manual, ready, busy, attempted):
    return known and not manual and not ready and not busy and not attempted

@test("reconexao automatica: politica")
def _():
    assert should_auto_reconnect(True, False, False, False, False)
    assert not should_auto_reconnect(False, False, False, False, False)
    assert not should_auto_reconnect(True, True, False, False, False)
    assert not should_auto_reconnect(True, False, True, False, False)
    assert not should_auto_reconnect(True, False, False, True, False)
    assert not should_auto_reconnect(True, False, False, False, True)


# v0.6.1: fracao da barra continua de bateria.
def battery_bar_fraction(percent):
    if percent is None or not (0 <= percent <= 100):
        return 0
    return percent / 100.0

@test("bateria: fracao da barra continua, invalido vazio")
def _():
    assert battery_bar_fraction(100) == 1
    assert abs(battery_bar_fraction(70) - 0.7) < 0.001
    assert battery_bar_fraction(0) == 0
    assert battery_bar_fraction(None) == 0
    assert battery_bar_fraction(101) == 0
    assert battery_bar_fraction(-1) == 0


# v0.6.2: politica do pull-to-refresh.
def pull_refresh_action(ready, busy, known):
    if ready:
        return "reread"
    if busy:
        return "waitBusy"
    return "reconnectKnown" if known else "scan"

@test("pull-to-refresh: politica")
def _():
    assert pull_refresh_action(True, False, True) == "reread"
    assert pull_refresh_action(True, False, False) == "reread"
    assert pull_refresh_action(False, True, True) == "waitBusy"
    assert pull_refresh_action(False, False, True) == "reconnectKnown"
    assert pull_refresh_action(False, False, False) == "scan"

failed=0
for name,fn in tests:
    try:
        fn(); print(f"PASS {name}")
    except AssertionError as e:
        failed+=1; print(f"FAIL {name}: {e}")
print(f"{len(tests)-failed}/{len(tests)} testes Python passaram.")
print("Nao prova aceitacao pelo C30 nem compila o Swift.")
raise SystemExit(1 if failed else 0)
