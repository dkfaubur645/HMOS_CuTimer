// Run with: node tests/smart-cube.test.cjs <path-to-typescript.js>
// Tests the actual .ets protocol/state/session code. Platform APIs are simulated;
// these tests do not claim validation of radio behavior or HarmonyOS native crypto.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const Module = require('node:module');
const crypto = require('node:crypto');
const vm = require('node:vm');
const ts = require(process.argv[2] || 'typescript');

require.extensions['.ets'] = (module, filename) => {
  const source = ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
    compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
  }).outputText;
  module._compile(source, filename);
};
const values = new Map();
global.AppStorage = {
  setOrCreate: (key, value) => values.set(key, value),
  set: (key, value) => values.set(key, value),
  get: key => values.get(key)
};
const realSetTimeout = global.setTimeout;
const realClearTimeout = global.clearTimeout;
const timers = new Map();
const timerDelays = new Map();
const timerDueTimes = new Map();
let nextTimer = 1;
global.setTimeout = (callback, delay) => { const id = nextTimer++; timers.set(id, callback); timerDelays.set(id, delay); timerDueTimes.set(id, hostTime + delay); return id; };
global.clearTimeout = id => { timers.delete(id); timerDelays.delete(id); timerDueTimes.delete(id); };
let hostTime = 1000;
let permission = 0;
let permissionGate = null;
let bluetoothOn = true;
let scanner = null;
let scanError = false;
let scanStops = 0;
const clients = [];
let profile;
let nextGattFailure = '';
class FakeGatt {
  callbacks = new Map();
  writes = [];
  closed = false;
  connected = false;
  failNotify = false;
  failure = '';
  constructor() { this.failure = nextGattFailure; nextGattFailure = ''; }
  async getServices() {
    if (this.failure === 'service') throw Object.assign(Error('invalid parameter'), { code: 401 });
    return [{ serviceUuid: profile.service, characteristics: [
      { serviceUuid: profile.service, characteristicUuid: profile.notify, characteristicValue: new ArrayBuffer(0), descriptors: [] },
      { serviceUuid: profile.service, characteristicUuid: profile.write, characteristicValue: new ArrayBuffer(0), descriptors: [], properties: { write: true } }
    ] }];
  }
  on(type, callback) { this.callbacks.set(type, callback); }
  connect() { this.connected = true; this.callbacks.get('BLEConnectionStateChange')({ state: 2 }); }
  async setCharacteristicChangeNotification() {
    if (this.failure === 'notify') throw Object.assign(Error('invalid parameter'), { code: 401 });
    if (this.failNotify) throw Error('notification failed');
  }
  async writeCharacteristicValue(characteristic) {
    if (this.failure === 'write') throw Object.assign(Error('invalid parameter'), { code: 401 });
    if (this.writeGate) await this.writeGate;
    this.writes.push(new Uint8Array(characteristic.characteristicValue));
  }
  disconnect() { this.connected = false; }
  close() { this.closed = true; }
  receive(bytes) {
    this.callbacks.get('BLECharacteristicChange')({ characteristicUuid: profile.notify, characteristicValue: bytes.buffer });
  }
}
const nativeCrypto = {
  CryptoMode: { ENCRYPT_MODE: 0, DECRYPT_MODE: 1 },
  createSymKeyGenerator: name => {
    assert.equal(name, 'AES128');
    return { convertKeySync: ({ data }) => Buffer.from(data) };
  },
  createCipher: name => {
    assert.equal(name, 'AES128|CBC|NoPadding');
    let cipher;
    return {
      initSync: (mode, key, params) => {
        assert.equal(params.algName, 'IvParamsSpec');
        cipher = (mode === 0 ? crypto.createCipheriv : crypto.createDecipheriv)('aes-128-cbc', key, params.iv.data);
        cipher.setAutoPadding(false);
      },
      doFinalSync: ({ data }) => ({ data: new Uint8Array(Buffer.concat([cipher.update(data), cipher.final()])) })
    };
  }
};
const originalLoad = Module._load;
Module._load = function (name, parent, main) {
  if (name === '@kit.CryptoArchitectureKit') return { cryptoFramework: nativeCrypto };
  if (name === '@kit.AbilityKit') return { abilityAccessCtrl: { createAtManager: () => ({
    requestPermissionsFromUser: async () => permissionGate ? await permissionGate : ({ authResults: [permission] })
  }) } };
  if (name === '@kit.BasicServicesKit') return { systemDateTime: { TimeType: { STARTUP: 0 }, getUptime: () => hostTime } };
  if (name === '@kit.ConnectivityKit') return {
    constant: { ProfileConnectionState: { STATE_CONNECTED: 2, STATE_DISCONNECTED: 0 } },
    access: { BluetoothState: { STATE_ON: 2 }, getState: () => bluetoothOn ? 2 : 0 },
    ble: {
      ScanDuty: { SCAN_MODE_LOW_LATENCY: 2 }, GattWriteType: { WRITE: 1, WRITE_NO_RESPONSE: 2 },
      on: (_type, callback) => scanner = callback,
      off: () => scanner = null,
      startBLEScan: (filters, options) => {
        assert.equal(filters, null, 'Unfiltered HarmonyOS BLE scans must pass null, not an empty array');
        assert.equal(options.interval, 0);
        if (scanError) throw Object.assign(Error('invalid parameter'), { code: 401 });
      },
      stopBLEScan: () => scanStops++,
      createGattClientDevice: () => { const client = new FakeGatt(); clients.push(client); return client; }
    }
  };
  return originalLoad.call(this, name, parent, main);
};

const root = path.join(__dirname, '../entry/src/main/ets/bluetooth');
const { CubeState, validPosition } = require(path.join(root, 'CubePosition.ets'));
const { GanCubeProtocol, GAN_PROFILES, BitReader, ganMacFromAdvertisement } = require(path.join(root, 'GanCubeProtocol.ets'));
const { GanCrypto, normalizeMac } = require(path.join(root, 'CryptoUtils.ets'));
const { SmartSolveSession } = require(path.join(root, 'SmartSolveSession.ets'));
const { SmartScrambleTracker } = require(path.join(root, 'SmartScrambleTracker.ets'));
const { SmartCubeEventType: E } = require(path.join(root, 'BleTypes.ets'));
const { SmartCubeManager } = require(path.join(root, 'SmartCubeManager.ets'));
const { createCubeMesh, projectCube, turnVector, validFacelets, orientVector } = require(path.join(root, '../utils/cube3d.ets'));
const { CubeOrientationTracker, identityOrientation, interpolateOrientation, multiplyOrientation, orientationDot } = require(path.join(root, '../utils/cubeOrientation.ets'));
const { SmartSolveTimeline, formatStepTime } = require(path.join(root, '../utils/smartSolveTimeline.ets'));
profile = GAN_PROFILES[0];

// Execute the actual TimerPage event handlers with only ArkUI rendering removed.
// This exercises automatic preparation/start/save, rather than duplicating that logic in a test.
function createTimerPage(manager, scramble = 'R2 U F') {
  const source = fs.readFileSync(path.join(root, '../components/TimerPage.ets'), 'utf8');
  const begin = source.indexOf('export default struct TimerPage');
  const end = source.indexOf('\n  build() {', begin);
  const logic = source.slice(begin, end).replace('export default struct', 'export default class')
    .replace(/@(?:Watch|StorageProp|StorageLink)\('[^']*'\)/g, '')
    .replace(/@(?:State|Link|Prop)\b/g, '') + '\n}';
  const compiled = ts.transpileModule(logic, { compilerOptions: {target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS} }).outputText;
  const records = [], intervals = new Map();
  const context = {
    exports: {}, ...require(path.join(root, '../models/types.ets')),
    SmartCubeSnapshot: require(path.join(root, 'BleTypes.ets')).SmartCubeSnapshot,
    SmartCubeEventType: E, SmartSolveSession, SmartScrambleTracker, CubeState,
    smartCubeManager: manager, cubeNow: () => hostTime,
    storageHelper: {addRecord: record => records.push(record)},
    $r: resource => resource, AppStorage: global.AppStorage,
    CustomDialogController: class { open() {} close() {} },
    CustomScrambleDialog: () => ({}), PenaltyDialog: () => ({}),
    DialogAlignment: {Center:0}, setKeepScreenOn: () => {},
    setTimeout: global.setTimeout, clearTimeout: global.clearTimeout,
    setInterval: callback => { const id = intervals.size + 1; intervals.set(id, callback); return id; },
    clearInterval: id => intervals.delete(id)
  };
  vm.runInNewContext(compiled, context, {filename:'TimerPage-logic.js'});
  const page = new context.exports.default();
  page.currentCubeType = context.CubeType.THREE; page.isTimerRunning = false;
  page.currentScramble = scramble; page.isCustomScramble = true;
  page.smartCube = manager.getSnapshot(); page.onSmartScrambleChanged();
  manager.subscribe(event => { page.smartCube = manager.getSnapshot(); page.onSmartCubeEvent(event); });
  return {page, records, intervals};
}

function loadComponentLogic(name, context, cut = '\n  build() {') {
  const source = fs.readFileSync(path.join(root, `../components/${name}.ets`), 'utf8');
  const begin = source.indexOf(`export default struct ${name}`);
  const end = source.indexOf(cut, begin);
  const logic = source.slice(begin, end).replace('export default struct', 'export default class')
    .replace(/@(?:Watch|StorageProp|StorageLink)\('[^']*'\)/g, '')
    .replace(/@(?:State|Link|Prop)\b/g, '') + '\n}';
  const compiled = ts.transpileModule(logic, {compilerOptions:{target:ts.ScriptTarget.ES2020,module:ts.ModuleKind.CommonJS}}).outputText;
  const scope = {exports:{}, ...context};
  vm.runInNewContext(compiled, scope, {filename:`${name}-logic.js`});
  return scope.exports.default;
}

function sampleSmartDetails() {
  return {deviceName:'GAN-i4', initialFacelets:CubeState.fromScramble('F R U').facelets(),
    moves:["U'", "R'", "F'"], timestamps:[0,250,1000], estimatedMoves:[false,true,false], timingEstimated:true};
}

function bits(bytes, start, length, value, little = false) {
  if (little) {
    for (let i = 0; i < length / 8; i++) bits(bytes, start + i * 8, 8, Math.floor(value / 256 ** i) & 255);
    return;
  }
  for (let i = 0; i < length; i++) {
    const at = start + i;
    bytes[at >> 3] |= (Math.floor(value / 2 ** (length - i - 1)) & 1) << (7 - at % 8);
  }
}
function statePacket(gen, serial, cube = new CubeState()) {
  const bytes = new Uint8Array(20);
  const base = gen === 2 ? 12 : gen === 3 ? 40 : 32;
  const edgeStart = gen === 2 ? 47 : gen === 3 ? 77 : 69;
  if (gen === 2) bits(bytes, 0, 4, 4);
  else if (gen === 3) bytes.set([0x55, 2, 17]);
  else bytes.set([0xED, 18]);
  bits(bytes, gen === 2 ? 4 : gen === 3 ? 24 : 16, gen === 2 ? 8 : 16, serial, gen !== 2);
  cube.cp.slice(0, 7).forEach((n, i) => bits(bytes, base + i * 3, 3, n));
  cube.co.slice(0, 7).forEach((n, i) => bits(bytes, base + 21 + i * 2, 2, n));
  cube.ep.slice(0, 11).forEach((n, i) => bits(bytes, edgeStart + i * 4, 4, n));
  cube.eo.slice(0, 11).forEach((n, i) => bits(bytes, edgeStart + 44 + i, 1, n));
  return bytes;
}
function movePacket(gen, serial, face = 1, direction = 0, time = 123456) {
  const bytes = new Uint8Array(20);
  if (gen === 2) {
    bits(bytes, 0, 4, 2); bits(bytes, 4, 8, serial);
    bits(bytes, 12, 4, face); bits(bytes, 16, 1, direction); bits(bytes, 47, 16, 100);
  } else {
    if (gen === 3) bytes.set([0x55, 1, 7]); else bytes.set([1, 7]);
    const base = gen === 3 ? 24 : 16;
    bits(bytes, base, 32, time, true); bits(bytes, base + 32, 16, serial, true);
    bits(bytes, base + 48, 2, direction); bits(bytes, base + 50, 6, [2, 32, 8, 1, 16, 4][face]);
  }
  return bytes;
}
function historyPacket(gen, serial, moves) {
  assert.equal(moves.length % 2, 0);
  const bytes = new Uint8Array(20);
  const length = 1 + moves.length / 2;
  if (gen === 3) bytes.set([0x55, 6, length, serial]);
  else bytes.set([0xD1, length, serial]);
  const base = gen === 3 ? 32 : 24;
  moves.forEach((move, i) => {
    bits(bytes, base + i * 4, 3, 'DUBFLR'.indexOf(move[0]));
    bits(bytes, base + i * 4 + 3, 1, move.endsWith("'") ? 1 : 0);
  });
  return bytes;
}
function gyroPacket(gen, q = { x: 0, y: 0, z: 0, w: 1 }) {
  const bytes = new Uint8Array(20);
  if (gen === 2) bits(bytes, 0, 4, 1); else bytes.set([0xEC, 10]);
  [q.w, q.x, q.y, q.z].forEach((value, i) => {
    bits(bytes, (gen === 2 ? 4 : 16) + i * 16, 16,
      (value < 0 ? 0x8000 : 0) | Math.round(Math.abs(value) * 0x7FFF));
  });
  return bytes;
}
function evt(type, timestamp = 1000, move = 'R') {
  return { type, timestamp, move, serial: 1, cubeTimestamp: 20, battery: -1, position: null };
}
const tests = [];
function test(name, fn) { tests.push([name, fn]); }
const settle = async () => { for (let i = 0; i < 15; i++) await Promise.resolve(); };
const device = { id: '11:22:33:44:55:66', mac: 'AA:BB:CC:DD:EE:FF', name: 'GAN-i4', rssi: -45, supported: true, brand: 'GAN' };

test('cubie moves match independent published F R facelet example', () => {
  assert.equal(CubeState.fromScramble('F R').facelets(), 'UUFUUFLLFUUURRRRRRFFRFFDFFDRRBDDBDDBLLDLLDLLDLBBUBBUBB');
});
test('all face turns and scramble inverses restore the cube', () => {
  for (const face of 'URFDLB') {
    assert(CubeState.fromScramble(`${face} ${face} ${face} ${face}`).isSolved());
    assert(CubeState.fromScramble(`${face}2 ${face}2`).isSolved());
    assert(CubeState.fromScramble(`${face} ${face}'`).isSolved());
  }
  const scramble = "R U2 F' L D B2 R2 F U' L2";
  const inverse = scramble.split(' ').reverse().map(m => m.endsWith('2') ? m : m.endsWith("'") ? m[0] : `${m}'`).join(' ');
  assert(CubeState.fromScramble(`${scramble} ${inverse}`).isSolved());
  assert.throws(() => CubeState.fromScramble('Rw'));
});
test('reject impossible orientations, parity and duplicated pieces', () => {
  for (const field of ['cp', 'co', 'ep', 'eo']) {
    const cube = new CubeState(); cube[field][0] = 1;
    assert(!validPosition(cube));
  }
  const cube = new CubeState(); [cube.ep[0], cube.ep[1]] = [cube.ep[1], cube.ep[0]];
  assert(!validPosition(cube));
});
test('MAC parsing and variable-length manufacturer advertisements', () => {
  assert.equal(normalizeMac('aa-bb-cc-dd-ee-ff'), 'AA:BB:CC:DD:EE:FF');
  assert.equal(normalizeMac('000000000000'), '');
  assert.equal(normalizeMac('BAD'), '');
  assert.equal(ganMacFromAdvertisement(new Uint8Array([2, 1, 6, 12, 255, 1, 7, 9, 8, 7, 255, 238, 221, 204, 187, 170])), 'AA:BB:CC:DD:EE:FF');
  assert.equal(ganMacFromAdvertisement(new Uint8Array([20, 255, 1])), '');
});
test('crypto uses native AES CBC with reversible overlapping 16/20 byte blocks', () => {
  for (const moyu of [false, true]) {
    const cipher = new GanCrypto(device.mac, moyu);
    for (const size of [16, 20]) {
      const plain = Uint8Array.from({ length: size }, (_, i) => i * 7);
      const before = plain.slice(); const encrypted = cipher.encrypt(plain);
      assert.deepEqual(plain, before);
      assert.notDeepEqual(encrypted, plain);
      assert.deepEqual(cipher.decrypt(encrypted), plain);
      assert.deepEqual(cipher.decrypt(cipher.encrypt(plain)), plain);
    }
  }
  assert.throws(() => new GanCrypto('bad'));
  assert.throws(() => new GanCrypto(device.mac).decrypt(new Uint8Array(15)));
});
test('bit reader preserves unsigned 32-bit little-endian timestamps and rejects truncation', () => {
  const reader = new BitReader(new Uint8Array([255, 254, 253, 252]));
  assert.equal(reader.get(0, 32, true), 0xFCFDFEFF);
  assert.throws(() => reader.get(31, 2));
});
const stateVectors = require('./fixtures/gan-state-vectors.json');
for (const vector of stateVectors.vectors) {
  test(`Gen${vector.generation}: upstream-verified fixed ${vector.solved ? 'solved' : 'F R'} state and ciphertext`, () => {
    const plain = new Uint8Array(Buffer.from(vector.plain, 'hex'));
    const cipher = new GanCrypto(stateVectors.mac);
    assert.equal(Buffer.from(cipher.encrypt(plain)).toString('hex'), vector.encrypted);
    const decrypted = cipher.decrypt(new Uint8Array(Buffer.from(vector.encrypted, 'hex')));
    assert.deepEqual(decrypted, plain);
    for (const packet of [plain, decrypted]) {
      const event = new GanCubeProtocol(vector.generation).parse(packet, 1000)[0];
      assert.equal(event.serial, 31);
      assert.equal(new CubeState(event.position).facelets(), vector.facelets);
      assert.equal(new CubeState(event.position).isSolved(), vector.solved);
    }
  });
}
for (const gen of [2, 3, 4]) {
  test(`Gen${gen}: snapshot, turns, duplicates and counter rollover`, () => {
    const driver = new GanCubeProtocol(gen);
    assert.deepEqual(driver.parse(movePacket(gen, 1), 1), []);
    const state = driver.parse(statePacket(gen, 255), 10)[0];
    assert.equal(state.type, E.STATE); assert(new CubeState(state.position).isSolved());
    const turn = driver.parse(movePacket(gen, 0, 5, 1), 20)[0];
    assert.equal(turn.move, "B'"); assert.equal(turn.serial, 0);
    assert.deepEqual(driver.parse(movePacket(gen, 0), 30), []);
    assert.deepEqual(driver.parse(movePacket(gen, 255), 30), []);
    assert.throws(() => driver.parse(new Uint8Array(10), 40));
  });
  test(`Gen${gen}: real scramble snapshots and malformed states`, () => {
    const driver = new GanCubeProtocol(gen);
    const expected = CubeState.fromScramble("R U2 F' D B L2");
    const state = driver.parse(statePacket(gen, 21, expected), 10)[0];
    assert.equal(new CubeState(state.position).facelets(), expected.facelets());
    const invalid = new CubeState(); invalid.cp[0] = 1;
    assert.throws(() => new GanCubeProtocol(gen).parse(statePacket(gen, 1, invalid), 20));
  });
  test(`Gen${gen}: battery response and non-mutating read requests`, () => {
    const driver = new GanCubeProtocol(gen); const bytes = new Uint8Array(20);
    if (gen === 2) bytes.set([0x90, 87]);
    else if (gen === 3) bytes.set([0x55, 0x10, 1, 87]);
    else bytes.set([0xEF, 3, 0, 0, 87]);
    assert.equal(driver.parse(bytes, 1)[0].battery, 87);
    assert.equal(driver.stateRequest().length, gen === 3 ? 16 : 20);
    assert.equal(driver.batteryRequest().length, gen === 3 ? 16 : 20);
  });
  test(`Gen${gen}: an unrecoverably large jump invalidates the sequence, snapshot repairs it`, () => {
    const driver = new GanCubeProtocol(gen);
    driver.parse(statePacket(gen, 10), 1);
    const events = driver.parse(movePacket(gen, gen === 2 ? 18 : 50), 2);
    assert.equal(events[0].type, E.GAP);
    assert.deepEqual(driver.parse(movePacket(gen, 19), 3), []);
    assert.equal(driver.parse(statePacket(gen, 19), 4)[0].type, E.STATE);
    assert.equal(driver.parse(movePacket(gen, 20), 5)[0].type, E.MOVE);
  });
}
test('a snapshot ahead of live moves starts recovery without cancelling a solve', () => {
  const driver = new GanCubeProtocol(4);
  driver.parse(statePacket(4, 10), 1);
  assert.equal(driver.parse(statePacket(4, 9), 2)[0].type, E.GAP);
  driver.parse(statePacket(4, 10), 2);
  assert.deepEqual(driver.parse(statePacket(4, 11, CubeState.fromScramble('R')), 3).map(e => e.type), [E.RECOVERING]);
  assert.deepEqual(driver.parse(movePacket(4, 11), 4).map(e => e.type), [E.MOVE, E.STATE, E.RECOVERED]);
});
test('smart solve starts only when armed and finishes only on a live solved move', () => {
  const session = new SmartSolveSession();
  assert(!session.accept(evt(E.MOVE), false));
  session.arm('initial', 'R U', 'GAN-i4');
  assert(!session.accept(evt(E.STATE), true));
  assert(!session.running);
  assert(!session.accept(evt(E.MOVE, 1000), false));
  assert(session.running);
  assert(session.accept(evt(E.MOVE, 2234, 'U'), true));
  assert.equal(session.elapsed, 1234);
  assert.deepEqual(session.timestamps, [0, 1234]);
  assert(!session.accept(evt(E.MOVE, 2300), true));
});
test('gaps, disconnects, recovered turns and clock reversal cannot produce a solve', () => {
  for (const end of [evt(E.GAP), evt(E.DISCONNECT), evt(E.MOVE, -1), evt(E.MOVE, 900)]) {
    const session = new SmartSolveSession(); session.arm('initial', '', 'GAN');
    session.accept(evt(E.MOVE, 1000), false);
    assert(!session.accept(end, true)); assert(!session.armed); assert(!session.running);
  }
});
test('BLE permission denial, disabled radio and scan failure release subscriptions', async () => {
  const manager = new SmartCubeManager();
  permission = -1; await manager.startScan({}); assert(!manager.getSnapshot().scanning);
  assert.match(manager.getSnapshot().status, /权限/);
  permission = 0; bluetoothOn = false; await manager.startScan({}); assert.match(manager.getSnapshot().status, /开启蓝牙/);
  bluetoothOn = true; scanError = true; await manager.startScan({});
  assert(!manager.getSnapshot().scanning); assert.equal(scanner, null); assert(scanStops > 0);
  assert.match(manager.getSnapshot().status, /搜索智能魔方失败.*401/);
  scanError = false;
});
test('closing the panel while permission is pending prevents a late scan', async () => {
  let grant;
  permissionGate = new Promise(resolve => grant = resolve);
  const manager = new SmartCubeManager();
  const pending = manager.startScan({});
  assert(manager.getSnapshot().scanning);
  manager.stopScan();
  grant({ authResults: [0] });
  await pending;
  assert(!manager.getSnapshot().scanning); assert.equal(scanner, null);
  permissionGate = null;
});
test('scan merges devices, preserves advertised MAC and labels unsupported brands', async () => {
  const manager = new SmartCubeManager(); await manager.startScan({});
  scanner([
    { deviceId: 'gan', deviceName: 'GAN-i4', rssi: -40, data: new ArrayBuffer(0) },
    { deviceId: 'qiyi', deviceName: 'QY-QYSC', rssi: -60, data: new ArrayBuffer(0) },
    { deviceId: 'other', deviceName: 'headset', rssi: -20, data: new ArrayBuffer(0) }
  ]);
  assert.equal(manager.getSnapshot().devices.length, 2);
  assert(manager.getSnapshot().devices[0].supported);
  assert(!manager.getSnapshot().devices[1].supported);
  manager.stopScan(); assert.equal(scanner, null);
});
test('BLE handshake waits for validated state, receives turns, rejects stale connection callbacks', async () => {
  const manager = new SmartCubeManager(); manager.init(); manager.connect(device, device.mac);
  const first = clients.at(-1); await settle();
  assert(manager.getSnapshot().connecting); assert(!manager.getSnapshot().connected);
  assert.equal(first.writes.length, 2);
  const cipher = new GanCrypto(device.mac);
  first.receive(cipher.encrypt(statePacket(4, 5)));
  assert(manager.getSnapshot().connected); assert(manager.getSnapshot().solved);
  first.receive(cipher.encrypt(movePacket(4, 6)));
  assert(!manager.getSnapshot().solved); assert.equal(manager.getSnapshot().recentMoves, 'R');
  const oldCallback = first.callbacks.get('BLECharacteristicChange');
  manager.disconnect(); assert(first.closed);
  oldCallback({ characteristicUuid: profile.notify, characteristicValue: cipher.encrypt(statePacket(4, 7)).buffer });
  assert(!manager.getSnapshot().connected);
  manager.connect(device, device.mac); await settle();
  const second = clients.at(-1);
  assert.notEqual(first, second);
  manager.disconnect();
});
test('connection timeout and malformed packets close GATT and cancel active sessions', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const first = clients.at(-1); [...timers.values()].at(-1)();
  assert(first.closed); assert.match(manager.getSnapshot().status, /超时/);
  manager.connect(device, device.mac); await settle();
  const second = clients.at(-1); second.receive(new Uint8Array(4));
  assert(second.closed); assert(!manager.getSnapshot().connected);
});
for (const [failure, stage] of [['service', '发现魔方服务'], ['notify', '订阅魔方转动通知'], ['write', '发送魔方命令']]) {
  test(`native 401 during ${failure} reports its stage and closes GATT`, async () => {
    const manager = new SmartCubeManager(); nextGattFailure = failure;
    manager.connect(device, device.mac); await settle();
    assert(clients.at(-1).closed); assert(!manager.getSnapshot().connecting);
    assert(manager.getSnapshot().status.includes(stage));
    assert(manager.getSnapshot().status.includes('401'));
  });
}
test('packet loss interrupts a running session and repaired snapshots cannot finish it', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1); const cipher = new GanCrypto(device.mac);
  const session = new SmartSolveSession();
  manager.subscribe(event => session.accept(event, manager.getSnapshot().solved));
  client.receive(cipher.encrypt(statePacket(4, 1, CubeState.fromScramble('F R'))));
  session.arm(manager.currentFacelets(), 'F R', 'GAN-i4');
  client.receive(cipher.encrypt(movePacket(4, 2)));
  assert(session.running);
  client.receive(cipher.encrypt(movePacket(4, 42)));
  assert(!session.armed); assert(!manager.getSnapshot().synced);
  client.receive(cipher.encrypt(statePacket(4, 42)));
  assert(manager.getSnapshot().synced); assert(!session.running); assert.equal(session.moves.length, 0);
  manager.disconnect();
});
test('background cancels pending connection and any armed solve', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1); manager.onBackground();
  assert(client.closed); assert(!manager.getSnapshot().connecting);
  const session = new SmartSolveSession(); session.arm('initial', '', 'GAN');
  manager.subscribe(event => session.accept(event, false)); manager.onBackground();
  assert(!session.armed);
});

for (const gen of [3, 4]) {
  test(`Gen${gen}: live turns after history repair advance state verification to the latest serial`, () => {
    const driver = new GanCubeProtocol(gen);
    driver.parse(statePacket(gen, 1), 100);
    driver.parse(movePacket(gen, 2, 0), 200);
    driver.parse(movePacket(gen, 4, 2), 400);
    // Serial 4 is already buffered. Request missing serial 3, not future serial 5.
    assert.equal(driver.recoveryRequests()[0][2], 3);
    driver.parse(historyPacket(gen, 3, ['R', 'U']), 450);
    driver.parse(movePacket(gen, 5, 4), 500);
    assert.deepEqual(driver.recoveryRequests(), [driver.stateRequest()]);
    const verified = driver.parse(statePacket(gen, 5, CubeState.fromScramble('U R F L')), 600);
    assert.deepEqual(verified.map(e => e.type), [E.STATE, E.RECOVERED]);
  });

  test(`Gen${gen}: a solve can keep turning beyond the original recovery deadline and save once`, async () => {
    profile = GAN_PROFILES.find(item => item.generation === gen);
    const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
    const client = clients.at(-1), cipher = new GanCrypto(device.mac), session = new SmartSolveSession(), saved = [];
    const received = [];
    manager.subscribe(event => {
      received.push(event);
      const s = manager.getSnapshot();
      if (session.accept(event, s.solved, !s.recovering)) saved.push(session.elapsed);
    });
    const advance = async time => {
      for (;;) {
        const due = [...timerDueTimes].filter(([, at]) => at <= time).sort((a, b) => a[1] - b[1])[0];
        if (!due) break;
        hostTime = due[1]; const callback = timers.get(due[0]); clearTimeout(due[0]); callback(); await settle();
      }
      hostTime = time;
    };
    hostTime = 1000;
    client.receive(cipher.encrypt(statePacket(gen, 1, CubeState.fromScramble('F R U'))));
    session.arm(manager.currentFacelets(), 'F R U', 'GAN-i4');
    client.receive(cipher.encrypt(movePacket(gen, 2, 0, 1)));
    await advance(1400); client.receive(cipher.encrypt(movePacket(gen, 4, 2, 1)));
    client.receive(cipher.encrypt(historyPacket(gen, 3, ["R'", "U'"])));
    // Continue turning while an authoritative state is still in flight.
    for (let serial = 5; serial <= 8; serial++) {
      await advance(2000 + (serial - 5) * 800);
      client.receive(cipher.encrypt(movePacket(gen, serial, 1)));
      assert(session.armed, `session cancelled at serial ${serial}`);
    }
    client.receive(cipher.encrypt(statePacket(gen, 8)));
    client.receive(cipher.encrypt(statePacket(gen, 8)));
    assert.deepEqual(saved, [3400]); assert(session.estimated);
    assert.equal(received.filter(e => e.type === E.GAP).length, 0);
    assert(!manager.getSnapshot().recovering);
    manager.disconnect(); profile = GAN_PROFILES[0];
  });

  test(`Gen${gen}: history requests split correctly across the counter rollover`, () => {
    const driver = new GanCubeProtocol(gen);
    driver.parse(statePacket(gen, 254), 100);
    assert.equal(driver.parse(movePacket(gen, 1), 200)[0].type, E.RECOVERING);
    const commands = driver.recoveryRequests();
    assert.equal(commands.length, 2);
    assert.deepEqual(Array.from(commands[0].slice(2, 6)), [255, 0, 2, 0]);
    assert.deepEqual(Array.from(commands[1].slice(2, 6)), [1, 0, 2, 0]);
    const first = driver.parse(historyPacket(gen, 255, ['R', 'U']), 300);
    assert.equal(first.find(e => e.type === E.MOVE).serial, 255);
    const rest = driver.parse(historyPacket(gen, 1, ['R', 'F']), 400).filter(e => e.type === E.MOVE);
    assert.deepEqual(rest.map(e => e.serial), [0, 1]);
    assert.deepEqual(driver.recoveryRequests()[0], driver.stateRequest());
  });
  test(`Gen${gen}: history request immediately after serial 255 has no empty range`, () => {
    const driver = new GanCubeProtocol(gen);
    driver.parse(statePacket(gen, 255), 100);
    driver.parse(movePacket(gen, 1), 200);
    const requests = driver.recoveryRequests();
    assert.equal(requests.length, 1);
    assert.deepEqual(Array.from(requests[0].slice(2, 6)), [1, 0, 2, 0]);
  });
  test(`Gen${gen}: out-of-order normal finish is saved once after state confirmation`, async () => {
    profile = GAN_PROFILES.find(item => item.generation === gen);
    const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
    const client = clients.at(-1), cipher = new GanCrypto(device.mac), session = new SmartSolveSession(), saved = [];
    manager.subscribe(event => {
      const s = manager.getSnapshot();
      if (session.accept(event, s.solved, !s.recovering)) saved.push(session.elapsed);
    });
    client.receive(cipher.encrypt(statePacket(gen, 1, CubeState.fromScramble('F R'))));
    session.arm(manager.currentFacelets(), 'F R', 'GAN-i4');
    hostTime = 1000; client.receive(cipher.encrypt(movePacket(gen, 2, 1, 1)));
    hostTime = 1400; client.receive(cipher.encrypt(statePacket(gen, 3)));
    assert(session.running); assert(manager.getSnapshot().recovering);
    hostTime = 1500; client.receive(cipher.encrypt(movePacket(gen, 3, 2, 1)));
    assert.deepEqual(saved, [500]); assert(!manager.getSnapshot().recovering);
    client.receive(cipher.encrypt(movePacket(gen, 3, 2, 1)));
    client.receive(cipher.encrypt(statePacket(gen, 2, CubeState.fromScramble('F'))));
    assert.deepEqual(saved, [500]); manager.disconnect();
    profile = GAN_PROFILES[0];
  });
}
test('Gen2 rolling move recovery retains a solve and waits for the matching state', async () => {
  profile = GAN_PROFILES.find(item => item.generation === 2);
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1), cipher = new GanCrypto(device.mac), session = new SmartSolveSession(), saved = [];
  manager.subscribe(event => {
    const s = manager.getSnapshot();
    if (session.accept(event, s.solved, !s.recovering)) saved.push(session.elapsed);
  });
  client.receive(cipher.encrypt(statePacket(2, 1, CubeState.fromScramble('F R U'))));
  session.arm(manager.currentFacelets(), 'F R U', 'GAN');
  hostTime = 1000; client.receive(cipher.encrypt(movePacket(2, 2, 0, 1)));
  const batch = movePacket(2, 4, 2, 1);
  bits(batch, 17, 4, 1); bits(batch, 21, 1, 1); bits(batch, 63, 16, 100);
  hostTime = 1600; client.receive(cipher.encrypt(batch));
  assert(session.armed); assert.deepEqual(saved, []);
  client.receive(cipher.encrypt(statePacket(2, 4)));
  assert.deepEqual(saved, [600]); assert.deepEqual(session.moves, ["U'", "R'", "F'"]);
  manager.disconnect(); profile = GAN_PROFILES[0];
});
test('a lost first-turn timestamp cannot invent a zero-time multi-move solve', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1), cipher = new GanCrypto(device.mac), session = new SmartSolveSession(), saved = [];
  manager.subscribe(event => {
    const s = manager.getSnapshot();
    if (session.accept(event, s.solved, !s.recovering)) saved.push(session.elapsed);
  });
  client.receive(cipher.encrypt(statePacket(4, 1, CubeState.fromScramble('F R'))));
  session.arm(manager.currentFacelets(), 'F R', 'GAN');
  hostTime = 1600; client.receive(cipher.encrypt(movePacket(4, 3, 2, 1)));
  client.receive(cipher.encrypt(historyPacket(4, 3, ["F'", "R'"])));
  client.receive(cipher.encrypt(statePacket(4, 3)));
  assert.deepEqual(saved, []); assert(!session.armed); assert.match(session.failureReason, /首转时间/);
  manager.disconnect();
});
test('a missing middle move is recovered, validated and saved with a timing estimate flag', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1), cipher = new GanCrypto(device.mac), session = new SmartSolveSession(), saved = [];
  manager.subscribe(event => {
    const s = manager.getSnapshot();
    if (session.accept(event, s.solved, !s.recovering)) saved.push(session.elapsed);
  });
  client.receive(cipher.encrypt(statePacket(4, 1, CubeState.fromScramble('F R U'))));
  session.arm(manager.currentFacelets(), 'F R U', 'GAN-i4');
  hostTime = 1000; client.receive(cipher.encrypt(movePacket(4, 2, 0, 1)));
  hostTime = 1600; client.receive(cipher.encrypt(movePacket(4, 4, 2, 1)));
  assert(session.running); assert(manager.getSnapshot().recovering);
  hostTime = 1650; client.receive(cipher.encrypt(historyPacket(4, 5, ['U', "F'", "R'", "U'"])));
  assert.deepEqual(saved, []); // History alone cannot confirm a solved state.
  assert.equal(manager.getSnapshot().solved, true);
  client.receive(cipher.encrypt(statePacket(4, 4)));
  assert.deepEqual(saved, [600]); assert(session.estimated);
  assert.deepEqual(session.moves, ["U'", "R'", "F'"]);
  assert.deepEqual(session.timestamps, [0, 300, 600]);
  assert.deepEqual(session.estimatedMoves, [false, true, false]);
  manager.disconnect();
});
test('bad recovered moves cannot finish against a contradictory authoritative state', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1), cipher = new GanCrypto(device.mac), session = new SmartSolveSession(), saved = [];
  manager.subscribe(event => {
    const s = manager.getSnapshot();
    if (session.accept(event, s.solved, !s.recovering)) saved.push(session.elapsed);
  });
  client.receive(cipher.encrypt(statePacket(4, 1, CubeState.fromScramble('F R U'))));
  session.arm(manager.currentFacelets(), 'F R U', 'GAN');
  hostTime = 1000; client.receive(cipher.encrypt(movePacket(4, 2, 0, 1)));
  hostTime = 1600; client.receive(cipher.encrypt(movePacket(4, 4, 2, 1)));
  client.receive(cipher.encrypt(statePacket(4, 4, CubeState.fromScramble('U'))));
  client.receive(cipher.encrypt(historyPacket(4, 5, ['U', "F'", "R'", "U'"])));
  assert.deepEqual(saved, []); assert(!session.armed); manager.disconnect();
});
test('duplicate packets cannot prolong stalled recovery or save an incomplete solve', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1), cipher = new GanCrypto(device.mac), session = new SmartSolveSession();
  manager.subscribe(event => session.accept(event, manager.getSnapshot().solved, !manager.getSnapshot().recovering));
  client.receive(cipher.encrypt(statePacket(4, 1, CubeState.fromScramble('F R'))));
  session.arm(manager.currentFacelets(), 'F R', 'GAN');
  hostTime = 1000; client.receive(cipher.encrypt(movePacket(4, 3, 2, 1)));
  const timer = [...timerDelays].find(([_id, delay]) => delay === 2500);
  hostTime = 2000;
  client.receive(cipher.encrypt(movePacket(4, 3, 2, 1)));
  client.receive(cipher.encrypt(statePacket(4, 3)));
  client.receive(cipher.encrypt(statePacket(4, 3)));
  assert.deepEqual([...timerDelays].filter(([_id, delay]) => delay === 2500), [timer]);
  assert(timer); timers.get(timer[0])();
  assert(!session.armed); assert.match(session.failureReason, /补全超时/);
  assert(!manager.getSnapshot().recovering); assert(!manager.getSnapshot().synced);
  manager.disconnect();
});

test('slow GATT writes do not accumulate history retries or restart them after recovery ends', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1), cipher = new GanCrypto(device.mac);
  hostTime = 1000; client.receive(cipher.encrypt(statePacket(4, 1, CubeState.fromScramble('F R U'))));
  client.receive(cipher.encrypt(movePacket(4, 2, 0, 1)));
  let release;
  client.writeGate = new Promise(resolve => release = resolve);
  client.receive(cipher.encrypt(movePacket(4, 4, 2, 1)));
  await settle();
  assert(![...timerDelays.values()].includes(350), 'retry must wait for native write completion');
  client.receive(cipher.encrypt(historyPacket(4, 3, ["R'", "U'"])));
  client.receive(cipher.encrypt(statePacket(4, 4)));
  assert(!manager.getSnapshot().recovering);
  release(); await settle();
  assert(![...timerDelays.values()].includes(350), 'completed recovery cannot schedule a stale retry');
  assert(![...timerDelays.values()].includes(2500));
  manager.disconnect();
});

for (const gen of [2, 3, 4]) {
  test(`Gen${gen}: reset writes the published device command and waits for confirmed solved state`, async () => {
    profile = GAN_PROFILES.find(item => item.generation === gen);
    const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
    const client = clients.at(-1), cipher = new GanCrypto(device.mac), session = new SmartSolveSession(), saved = [];
    manager.subscribe(event => {
      const s = manager.getSnapshot();
      if (session.accept(event, s.solved, !s.recovering)) saved.push(session.elapsed);
    });
    hostTime = 1000; client.receive(cipher.encrypt(statePacket(gen, 120, CubeState.fromScramble('F R U'))));
    session.arm(manager.currentFacelets(), 'F R U', 'GAN');
    client.receive(cipher.encrypt(movePacket(gen, 121, 0, 1)));
    assert(session.running);
    const before = client.writes.length;
    const pending = manager.resetState();
    assert(!session.armed); assert.match(session.failureReason, /重置/);
    assert(manager.getSnapshot().resetting); assert(!manager.getSnapshot().synced);
    // Messages queued before the device write completes cannot acknowledge reset.
    client.receive(cipher.encrypt(statePacket(gen, 121)));
    assert(manager.getSnapshot().resetting);
    await pending; await settle();
    const expected = gen === 2 ? [10,5,57,119,0,0,1,35,69,103,137,171,0,0,0,0,0,0,0,0] :
      gen === 3 ? [104,5,5,57,119,0,0,1,35,69,103,137,171,0,0,0] :
      [210,13,5,57,119,0,0,1,35,69,103,137,171,0,0,0,0,0,0,0];
    assert.deepEqual(Array.from(cipher.decrypt(client.writes[before])), expected);
    const driver = new GanCubeProtocol(gen);
    assert.deepEqual(cipher.decrypt(client.writes[before + 1]), driver.stateRequest());
    await manager.resetState(); // A second press cannot issue another device reset.
    assert.equal(client.writes.length, before + 2);
    client.receive(cipher.encrypt(statePacket(gen, 121, CubeState.fromScramble('F R'))));
    assert(manager.getSnapshot().resetting); assert(!manager.getSnapshot().synced);
    // Firmware can reset or preserve its move counter; accept a fresh solved snapshot either way.
    const serial = gen === 3 ? 121 : 0;
    client.receive(cipher.encrypt(statePacket(gen, serial)));
    assert(!manager.getSnapshot().resetting); assert(manager.getSnapshot().synced);
    assert(manager.getSnapshot().solved); assert.equal(manager.currentFacelets(), new CubeState().facelets());
    assert.equal(manager.getSnapshot().moveCount, 0); assert.equal(manager.getSnapshot().recentMoves, '');
    assert.deepEqual(saved, []);
    assert(![...timerDelays.values()].includes(500)); assert(![...timerDelays.values()].includes(5000));
    client.receive(cipher.encrypt(movePacket(gen, serial + 1, 1)));
    assert.equal(manager.currentFacelets(), CubeState.fromScramble('R').facelets());
    assert.equal(manager.getSnapshot().moveCount, 1);
    manager.disconnect(); profile = GAN_PROFILES[0];
  });
}

test('reset cancels history recovery and never claims success when firmware ignores the command', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1), cipher = new GanCrypto(device.mac);
  client.receive(cipher.encrypt(statePacket(4, 1, CubeState.fromScramble('F R U'))));
  client.receive(cipher.encrypt(movePacket(4, 3, 1, 1))); await settle();
  assert(manager.getSnapshot().recovering);
  await manager.resetState(); await settle();
  assert(!manager.getSnapshot().recovering);
  assert(![...timerDelays.values()].includes(350)); assert(![...timerDelays.values()].includes(2500));
  client.receive(cipher.encrypt(historyPacket(4, 3, ["R'", "U'"])));
  client.receive(cipher.encrypt(statePacket(4, 3, CubeState.fromScramble('F'))));
  assert(!manager.getSnapshot().synced); assert(!manager.getSnapshot().solved);
  const retry = [...timerDelays].find(([, delay]) => delay === 500);
  assert(retry); const before = client.writes.length; timers.get(retry[0])(); await settle();
  assert.equal(client.writes.length, before + 1);
  const timeout = [...timerDelays].find(([, delay]) => delay === 5000);
  timers.get(timeout[0])();
  assert(client.closed); assert(!manager.getSnapshot().resetting);
  assert(!manager.getSnapshot().synced); assert.match(manager.getSnapshot().status, /重置超时/);
  manager.disconnect();
});

test('reset write failures release reset state and stale writes cannot affect a new connection', async () => {
  const manager = new SmartCubeManager();
  await manager.resetState(); assert(!manager.getSnapshot().resetting);
  manager.connect(device, device.mac); await settle();
  const first = clients.at(-1), cipher = new GanCrypto(device.mac);
  first.receive(cipher.encrypt(statePacket(4, 1)));
  first.failure = 'write'; await manager.resetState(); await settle();
  assert(first.closed); assert(!manager.getSnapshot().resetting);
  assert.match(manager.getSnapshot().status, /401/);
  manager.connect(device, device.mac); await settle();
  const second = clients.at(-1); second.receive(cipher.encrypt(statePacket(4, 1)));
  let release; second.writeGate = new Promise(resolve => release = resolve);
  const pending = manager.resetState(); await settle();
  manager.disconnect(); manager.connect(device, device.mac); await settle();
  const third = clients.at(-1); third.receive(cipher.encrypt(statePacket(4, 50, CubeState.fromScramble('R'))));
  const before = third.writes.length;
  release(); await pending; await settle();
  assert(!manager.getSnapshot().resetting); assert(manager.getSnapshot().synced);
  assert.equal(third.writes.length, before);
  assert.equal(manager.currentFacelets(), CubeState.fromScramble('R').facelets());
  manager.disconnect();
});
test('a valid single-turn finish and same-host-timestamp burst do not get discarded', () => {
  const single = new SmartSolveSession(); single.arm('initial', '', 'GAN');
  assert(single.accept(evt(E.MOVE, 1000), true)); assert.equal(single.elapsed, 0);
  const burst = new SmartSolveSession(); burst.arm('initial', '', 'GAN');
  burst.accept({ ...evt(E.MOVE, 1000), cubeTimestamp: 500 }, false);
  assert(burst.accept({ ...evt(E.MOVE, 1000), cubeTimestamp: 850 }, true));
  assert.equal(burst.elapsed, 350); assert(burst.estimated);
});
for (const gen of [2, 4]) {
  test(`Gen${gen}: fixed gyro bytes decode signed magnitudes without changing the move sequence`, () => {
    const driver = new GanCubeProtocol(gen);
    // Fixed sign-magnitude words: w=0x5A82, x=0xDA82, y=z=0, MSB first.
    const bytes = Buffer.from(gen === 2 ? '15a82da8200000000000000000000000000000000' :
      'ec0a5a82da82000000000000000000000000000000', 'hex');
    const events = driver.parse(bytes, 1000);
    assert.equal(events.length, 1); assert.equal(events[0].type, E.GYRO);
    assert.equal(events[0].timestamp, 1000);
    const q = events[0].quaternion;
    assert(Math.abs(q.w - Math.SQRT1_2) < 1e-8); assert(Math.abs(q.x + Math.SQRT1_2) < 1e-8);
    assert.equal(q.y, 0); assert.equal(q.z, 0);
    driver.parse(statePacket(gen, 1), 1010);
    assert.deepEqual(driver.parse(gyroPacket(gen, {x:0,y:0,z:0,w:0}), 1020), []);
    driver.parse(bytes, 1030);
    assert.deepEqual(driver.parse(movePacket(gen, 2), 1040).map(e => e.type), [E.MOVE]);
  });
}

test('Gen3 ignores unknown gyro frames instead of interpreting them as moves', () => {
  const driver = new GanCubeProtocol(3);
  driver.parse(statePacket(3, 1), 1000);
  const bytes = new Uint8Array(20); bytes.set([0x55, 0xEC, 10]);
  assert.deepEqual(driver.parse(bytes, 1010), []);
  assert.equal(driver.parse(movePacket(3, 2), 1020)[0].type, E.MOVE);
});

test('gyro axis conversion, non-identity calibration and recenter preserve the cube coordinate system', () => {
  const closeVector = (actual, expected) => ['x','y','z'].forEach(k => assert(Math.abs(actual[k] - expected[k]) < 1e-8, `${k}: ${actual[k]} != ${expected[k]}`));
  const axes = [
    [{x:Math.SQRT1_2,y:0,z:0,w:Math.SQRT1_2}, {x:0,y:1,z:0}, {x:0,y:0,z:1}],
    [{x:0,y:Math.SQRT1_2,z:0,w:Math.SQRT1_2}, {x:1,y:0,z:0}, {x:0,y:-1,z:0}],
    [{x:0,y:0,z:Math.SQRT1_2,w:Math.SQRT1_2}, {x:0,y:0,z:1}, {x:1,y:0,z:0}]
  ];
  for (const [raw, vector, expected] of axes) {
    const tracker = new CubeOrientationTracker(); tracker.update(identityOrientation());
    closeVector(orientVector(vector, tracker.update(raw)), expected);
  }
  const tracker = new CubeOrientationTracker();
  const reference = {x:0,y:0,z:Math.sin(0.4),w:Math.cos(0.4)};
  assert.deepEqual(tracker.update(reference), identityOrientation());
  const raw = multiplyOrientation(reference, axes[0][0]);
  closeVector(orientVector({x:0,y:1,z:0}, tracker.update(raw)), {x:0,y:0,z:1});
  tracker.recenter();
  closeVector(orientVector({x:0,y:1,z:0}, tracker.update(raw)), {x:0,y:1,z:0});
  assert.equal(tracker.update({x:NaN,y:0,z:0,w:1}), null);
  tracker.reset(); assert.deepEqual(tracker.update(identityOrientation()), identityOrientation());
});

test('orientation smoothing follows the short arc, remains normalized and converges without a sign-flip spin', () => {
  const q = {x:0,y:Math.SQRT1_2,z:0,w:Math.SQRT1_2};
  const negative = {x:0,y:-q.y,z:0,w:-q.w};
  assert(Math.abs(orientationDot(interpolateOrientation(q, negative, 0.5), q)) > 1 - 1e-10);
  let current = identityOrientation();
  for (let frame = 0; frame < 50; frame++) {
    current = interpolateOrientation(current, frame % 2 ? q : negative, 1 - Math.exp(-16 / 40));
    assert(Math.abs(orientationDot(current, current) - 1) < 1e-10);
  }
  assert(Math.abs(orientationDot(current, q)) > 0.999999);
  const halfway = interpolateOrientation(identityOrientation(), q, 0.5);
  const v = orientVector({x:0,y:0,z:1}, halfway);
  assert(Math.abs(v.x - Math.SQRT1_2) < 1e-8); assert(Math.abs(v.z - Math.SQRT1_2) < 1e-8);
});

test('high-rate gyro samples publish the latest pose separately and cannot start, finish or distort a solve', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1), cipher = new GanCrypto(device.mac), session = new SmartSolveSession(), saved = [], events = [];
  manager.subscribe(event => {
    events.push(event.type); const s = manager.getSnapshot();
    if (session.accept(event, s.solved, !s.recovering)) saved.push(session.elapsed);
  });
  hostTime = 1000; client.receive(cipher.encrypt(statePacket(4, 1, CubeState.fromScramble('F R'))));
  session.arm(manager.currentFacelets(), 'F R', 'GAN-i4');
  client.receive(cipher.encrypt(gyroPacket(4)));
  const first = values.get('smartCubeOrientation'); assert(first.quaternion);
  assert(!session.running); assert(!events.includes(E.GYRO));
  hostTime = 1100; client.receive(cipher.encrypt(movePacket(4, 2, 1, 1)));
  // First sample publishes immediately after a gap; the rest coalesce into one trailing update.
  client.receive(cipher.encrypt(gyroPacket(4)));
  const snapshot = manager.getSnapshot(), before = values.get('smartCubeOrientation'), count = events.length;
  hostTime = 1110;
  for (let i = 0; i < 200; i++) client.receive(cipher.encrypt(gyroPacket(4, {x:0,y:0,z:Math.SQRT1_2,w:Math.SQRT1_2})));
  assert.equal(values.get('smartCubeOrientation'), before); assert.equal(manager.getSnapshot(), snapshot);
  assert.equal(events.length, count); assert.equal(session.elapsed, 0); assert(session.running);
  const timer = [...timerDelays].find(([, delay]) => delay === 22);
  assert(timer); assert.equal([...timerDelays.values()].filter(delay => delay === 22).length, 1);
  hostTime = 1132; timers.get(timer[0])();
  const latest = values.get('smartCubeOrientation');
  assert.equal(latest.timestamp, 1110); assert(Math.abs(latest.quaternion.y - Math.SQRT1_2) < 0.0001);
  manager.recenterOrientation();
  assert.deepEqual(values.get('smartCubeOrientation').quaternion, identityOrientation());
  assert(values.get('smartCubeOrientation').epoch > latest.epoch);
  assert.equal(events.length, count);
  hostTime = 1500; client.receive(cipher.encrypt(movePacket(4, 3, 2, 1)));
  assert.deepEqual(saved, [400]); assert.deepEqual(session.moves, ["R'", "F'"]);
  manager.disconnect(); assert.equal(values.get('smartCubeOrientation').quaternion, null);
});

test('gyro packets and calibration cannot postpone a genuine recovery timeout, and reset drops queued poses', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1), cipher = new GanCrypto(device.mac);
  hostTime = 1000; client.receive(cipher.encrypt(statePacket(4, 1)));
  client.receive(cipher.encrypt(movePacket(4, 3)));
  const deadline = [...timerDelays].find(([, delay]) => delay === 2500);
  client.receive(cipher.encrypt(gyroPacket(4))); hostTime = 1001;
  client.receive(cipher.encrypt(gyroPacket(4, {x:Math.SQRT1_2,y:0,z:0,w:Math.SQRT1_2})));
  manager.recenterOrientation();
  assert.deepEqual([...timerDelays].filter(([, delay]) => delay === 2500), [deadline]);
  assert(manager.getSnapshot().recovering);
  const pending = manager.resetState(); await pending; await settle();
  assert.equal(values.get('smartCubeOrientation').quaternion, null);
  client.receive(cipher.encrypt(gyroPacket(4))); assert.equal(values.get('smartCubeOrientation').quaternion, null);
  client.receive(cipher.encrypt(statePacket(4, 0)));
  client.receive(cipher.encrypt(gyroPacket(4, {x:Math.SQRT1_2,y:0,z:0,w:Math.SQRT1_2})));
  assert.deepEqual(values.get('smartCubeOrientation').quaternion, identityOrientation());
  manager.disconnect();
});

test('scramble tracking accepts split half turns, undoes mistakes and rewinds completed steps', () => {
  const tracker = new SmartScrambleTracker(), cube = new CubeState();
  tracker.configure('R2 U F'); tracker.synchronize(cube.facelets());
  const turn = move => { cube.apply(move); tracker.accept(move, cube.facelets()); };
  turn("R'"); assert.equal(tracker.completed, 0); assert.equal(tracker.partial, 3);
  turn('D'); assert.match(tracker.hint(), /D'/); assert.equal(tracker.completed, 0);
  turn('U'); assert.match(tracker.hint(), /U'/);
  turn("U'"); assert.match(tracker.hint(), /D'/);
  turn("D'"); assert.equal(tracker.error, ''); assert.equal(tracker.partial, 3);
  turn("R'"); assert.equal(tracker.completed, 1);
  turn('U'); assert.equal(tracker.completed, 2);
  turn("U'"); assert.equal(tracker.completed, 1);
  turn('U'); turn('F'); assert(tracker.ready);
  tracker.configure('x R U'); assert(!tracker.valid);
  tracker.configure("R R'"); assert(!tracker.valid);
  tracker.configure('F U'); tracker.synchronize(CubeState.fromScramble('R').facelets());
  assert(!tracker.started); assert.match(tracker.hint(), /先还原/);
  tracker.accept('U', CubeState.fromScramble('F U').facelets()); assert(!tracker.ready);
  tracker.accept("R'", new CubeState().facelets()); assert(tracker.started);
});

test('TimerPage automatically arms after the final scramble turn and starts only on the next turn', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1), cipher = new GanCrypto(device.mac);
  const {page, records, intervals} = createTimerPage(manager);
  hostTime = 1000; client.receive(cipher.encrypt(statePacket(4, 0)));
  let serial = 0;
  const turn = (move, time) => {
    hostTime = time;
    client.receive(cipher.encrypt(movePacket(4, ++serial, 'URFDLB'.indexOf(move[0]), move.endsWith("'") ? 1 : 0)));
  };
  turn('R', 1100); assert.equal(page.smartGuideCompleted, 0); assert(!page.smartArmed);
  turn('D', 1200); assert(page.smartGuideError); assert(!page.isTimerRunning);
  turn("D'", 1300); assert(!page.smartGuideError);
  turn('R', 1400); assert.equal(page.smartGuideCompleted, 1);
  turn('U', 1500); assert.equal(page.smartGuideCompleted, 2);
  turn('F', 1600); assert.equal(page.smartGuideCompleted, 3);
  assert(page.smartArmed); assert(!page.smartSession.running); assert(!page.isTimerRunning);
  assert.equal(records.length, 0);
  turn("F'", 2000); assert(page.isTimerRunning); assert.equal(page.smartSession.startedAt, 2000);
  turn("U'", 2500); turn('R', 2800); turn('R', 3100);
  assert.equal(records.length, 1); assert.equal(records[0].time, 1100);
  assert.equal(records[0].scramble, 'R2 U F');
  assert.deepEqual(Array.from(records[0].smartCube.moves), ["F'", "U'", 'R', 'R']);
  assert.deepEqual(Array.from(records[0].smartCube.estimatedMoves), [false, false, false, false]);
  assert(!page.isTimerRunning); assert.equal(intervals.size, 0);
  assert.equal(page.smartGuideCompleted, 0); assert(!page.smartArmed);
  turn('R', 3500); turn('R', 3600); turn('U', 3700); turn('F', 3800);
  assert(page.smartArmed); assert(!page.isTimerRunning); assert.equal(records.length, 1);
  manager.disconnect();
});

test('TimerPage waits for recovered scramble validation, supports pause, and respects the auto-timing switch', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1), cipher = new GanCrypto(device.mac);
  const {page, records} = createTimerPage(manager, 'R U');
  hostTime = 1000; client.receive(cipher.encrypt(statePacket(4, 0)));
  client.receive(cipher.encrypt(movePacket(4, 1, 1)));
  client.receive(cipher.encrypt(statePacket(4, 2, CubeState.fromScramble('R U'))));
  assert(!page.smartArmed); assert(manager.getSnapshot().recovering);
  client.receive(cipher.encrypt(movePacket(4, 2, 0)));
  assert(page.smartArmed); assert(!page.smartSession.running);
  page.armSmartSolve(); assert(!page.smartArmed); assert(page.smartGuidePaused);
  client.receive(cipher.encrypt(statePacket(4, 2, CubeState.fromScramble('R U'))));
  assert(!page.smartArmed);
  page.armSmartSolve(); assert(page.smartArmed);
  page.smartAutoTiming = false; page.onSmartModeChanged();
  assert(!page.smartArmed);
  client.receive(cipher.encrypt(movePacket(4, 3, 0, 1)));
  client.receive(cipher.encrypt(movePacket(4, 4, 1, 1)));
  assert(!page.isTimerRunning); assert.equal(records.length, 0);
  page.smartAutoTiming = true; page.showScramble = false; page.onSmartModeChanged();
  client.receive(cipher.encrypt(movePacket(4, 5, 2)));
  assert(!page.isTimerRunning); assert(!page.smartArmed); // Free scramble keeps an explicit ready action.
  page.armSmartSolve(); assert(page.smartArmed);
  hostTime = 2000; client.receive(cipher.encrypt(movePacket(4, 6, 2, 1)));
  assert.equal(records.length, 1); assert.equal(records[0].scramble, '');
  manager.disconnect();
});

test('TimerPage cancels auto preparation when the formula, page or visibility mode changes', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1), cipher = new GanCrypto(device.mac);
  const {page, records} = createTimerPage(manager, 'R');
  client.receive(cipher.encrypt(statePacket(4, 0)));
  client.receive(cipher.encrypt(movePacket(4, 1, 1))); assert(page.smartArmed);
  page.currentScramble = 'F'; page.onSmartScrambleChanged();
  assert(!page.smartArmed); assert(!page.smartGuide.started);
  client.receive(cipher.encrypt(movePacket(4, 2, 1, 1)));
  client.receive(cipher.encrypt(movePacket(4, 3, 2))); assert(page.smartArmed);
  page.isActive = false; page.onActiveChanged(); assert(!page.smartArmed);
  client.receive(cipher.encrypt(movePacket(4, 4, 2, 1))); assert.equal(records.length, 0);
  page.isActive = true; page.onActiveChanged();
  client.receive(cipher.encrypt(movePacket(4, 5, 2))); assert(page.smartArmed);
  page.showScramble = false; page.onSmartModeChanged(); assert(!page.smartArmed);
  manager.disconnect();
});

test('TimerPage stops a running automatic solve when disconnect has already cleared the connected flag', async () => {
  const manager = new SmartCubeManager(); manager.connect(device, device.mac); await settle();
  const client = clients.at(-1), cipher = new GanCrypto(device.mac);
  const {page, records, intervals} = createTimerPage(manager, 'R');
  hostTime = 1000; client.receive(cipher.encrypt(statePacket(4, 0)));
  client.receive(cipher.encrypt(movePacket(4, 1, 1))); assert(page.smartArmed);
  hostTime = 1500; client.receive(cipher.encrypt(movePacket(4, 2, 1))); assert(page.isTimerRunning);
  manager.disconnect();
  assert(!page.smartCube.connected); assert(!page.smartArmed); assert(!page.isTimerRunning);
  assert.equal(intervals.size, 0); assert.equal(records.length, 0); assert.match(page.smartHint, /断开/);
});

test('smart settings default on, survive a new preferences instance and are not overwritten by manager init', () => {
  const data = new Map(); let flushes = 0;
  const source = fs.readFileSync(path.join(root, '../utils/storage.ets'), 'utf8').replace(/^import .*\r?\n/gm, '');
  const context = {exports:{}, console, ...require(path.join(root, '../models/types.ets')),
    preferences:{getPreferencesSync: () => ({getSync:(key, fallback) => data.has(key) ? data.get(key) : fallback,
      putSync:(key, value) => data.set(key, value), flushSync:() => flushes++})}};
  vm.runInNewContext(ts.transpileModule(source, {compilerOptions:{target:ts.ScriptTarget.ES2020,module:ts.ModuleKind.CommonJS}}).outputText, context);
  const first = new context.exports.StorageHelper(); first.init({});
  assert(first.getSmartCubeAutoTiming()); assert(first.getSmartCubeFollowGyro());
  first.setSmartCubeAutoTiming(false); first.setSmartCubeFollowGyro(false);
  const next = new context.exports.StorageHelper(); next.init({});
  assert.equal(next.getSmartCubeAutoTiming(), false); assert.equal(next.getSmartCubeFollowGyro(), false);
  assert.equal(flushes, 2);
  values.set('smartCubeAutoTiming', false); values.set('smartCubeFollowGyro', false);
  new SmartCubeManager().init();
  assert.equal(values.get('smartCubeAutoTiming'), false); assert.equal(values.get('smartCubeFollowGyro'), false);
  values.delete('smartCubeAutoTiming'); values.delete('smartCubeFollowGyro');
  new SmartCubeManager().init();
  assert.equal(values.get('smartCubeAutoTiming'), true); assert.equal(values.get('smartCubeFollowGyro'), true);
});

test('API 26 material uses native light feedback, caches materials and leaves API 23 or unsupported devices untouched', () => {
  const source = fs.readFileSync(path.join(root, '../utils/immersiveMaterial.ets'), 'utf8').replace(/^import .*\r?\n/gm, '');
  const compiled = ts.transpileModule(source, {compilerOptions:{target:ts.ScriptTarget.ES2020,module:ts.ModuleKind.CommonJS}}).outputText;
  for (const [version, supported] of [[23, false], [26, false], [26, true]]) {
    let apiChecks = 0, materialChecks = 0, created = 0;
    const applied = [], context = {exports:{}, deviceInfo:{sdkApiVersion:version,
      apiAvailable: value => { assert(version >= 26); assert.equal(value, '26.0.0'); apiChecks++; return true; }},
      uiMaterial:{isImmersiveMaterialSupported:() => {materialChecks++; return supported;},
        ImmersiveStyle:{THIN:1,REGULAR:2}, ImmersiveMaterial:class {constructor(options) {created++; this.options = options;}}}};
    vm.runInNewContext(compiled, context);
    const instance = {systemMaterial: material => applied.push(material)};
    context.exports.immersiveCard.applyNormalAttribute(instance);
    context.exports.immersiveButton.applyNormalAttribute(instance);
    context.exports.immersiveButton.applyNormalAttribute(instance);
    if (version < 26) {
      assert.equal(apiChecks, 0); assert.equal(materialChecks, 0); assert.equal(applied.length, 0);
    } else if (!supported) {
      assert.equal(created, 0); assert.equal(applied.length, 0);
    } else {
      assert.equal(created, 2); assert.equal(applied.length, 3); assert.equal(applied[1], applied[2]);
      assert.equal(applied[0].options.interactive, false); assert.equal(applied[0].options.lightEffect, null);
      assert.equal(applied[1].options.interactive, true); assert(applied[1].options.lightEffect);
    }
  }
});

test('smart solve timeline reconstructs the saved initial state, every step and solved final state', () => {
  const details = sampleSmartDetails(), original = JSON.stringify(details);
  const timeline = new SmartSolveTimeline(details, 1000);
  assert(timeline.replayable); assert(timeline.validTimes); assert.equal(timeline.tps, '3.00');
  assert.equal(timeline.faceletsAt(0), details.initialFacelets);
  assert.equal(timeline.faceletsAt(1), CubeState.fromScramble('F R').facelets());
  assert.equal(timeline.faceletsAt(2), CubeState.fromScramble('F').facelets());
  assert.equal(timeline.faceletsAt(3), new CubeState().facelets());
  for (const index of [-1, 0.5, 4, NaN]) assert.equal(timeline.faceletsAt(index), '');
  assert.deepEqual(timeline.steps.map(s => s.interval), [null,250,750]);
  assert.deepEqual(timeline.steps.map(s => s.estimated), [false,true,false]);
  assert.equal(timeline.delayBefore(1), 0); assert.equal(timeline.delayBefore(3), 750);
  assert.match(timeline.copyText(), /2\tR'\t0.250\t0.250\t估算/);
  assert.match(timeline.copyText(), /1\tU'\t0.000\t首转/);
  assert.equal(JSON.stringify(details), original);
});

test('legacy timelines keep steps without inventing missing times or an unverifiable initial state', () => {
  const legacy = sampleSmartDetails(); delete legacy.estimatedMoves;
  const conservative = new SmartSolveTimeline(legacy, 1000);
  assert(conservative.steps.every(s => s.estimated));
  for (const times of [undefined, [], [0,250], [10,250,1000], [0,500,250], [0,250,1001], [0,NaN,1000], [0,Infinity,1000]]) {
    const timeline = new SmartSolveTimeline({...legacy,timestamps:times}, 1000);
    assert(timeline.replayable); assert(!timeline.validTimes);
    assert(timeline.steps.every(s => s.elapsed === null && s.interval === null));
    assert.equal(timeline.delayBefore(2), 350); assert.match(timeline.copyText(), /—/);
  }
  for (const initialFacelets of ['', undefined, new CubeState().facelets(), 'invalid']) {
    const timeline = new SmartSolveTimeline({...legacy,initialFacelets}, 1000);
    assert(!timeline.replayable); assert.equal(timeline.steps.length, 3); assert.equal(timeline.faceletsAt(0), '');
  }
  const invalidMove = new SmartSolveTimeline({...legacy,moves:["U'",'X',"F'"]}, 1000);
  assert(!invalidMove.replayable); assert.equal(invalidMove.steps[1].move, 'X');
  const zero = new SmartSolveTimeline({deviceName:'GAN', initialFacelets:CubeState.fromScramble('R').facelets(),
    moves:["R'"], timestamps:[0]}, 0);
  assert(zero.replayable); assert(zero.validTimes); assert.equal(zero.tps, '—');
  assert.equal(formatStepTime(1234), '1.234'); assert.equal(formatStepTime(null), '—');
});

test('replay playback, seeking, closing and changing records cancel pending timers without mutating the recording', () => {
  const {SmartCubeSnapshot} = require(path.join(root, 'BleTypes.ets'));
  const Component = loadComponentLogic('SmartSolveRecord', {SmartCubeSnapshot, SmartSolveTimeline,
    Scroller:class {scrollToIndex() {}}, ScrollAlign:{CENTER:0}, setTimeout:global.setTimeout, clearTimeout:global.clearTimeout}, '\n  @Builder');
  const view = new Component(), details = sampleSmartDetails(), original = JSON.stringify(details);
  view.details = details; view.duration = 1000; view.reload(); view.showSteps = true;
  assert.equal(view.currentStep, 0); assert.equal(view.replay.facelets, details.initialFacelets);
  const tick = () => {const id = view.playbackTimer, callback = timers.get(id); clearTimeout(id); assert(callback); callback();};
  view.togglePlayback(); assert(view.playing); assert.equal(timerDelays.get(view.playbackTimer), 16);
  tick(); assert.equal(view.currentStep, 1); assert.equal(timerDelays.get(view.playbackTimer), 250);
  view.togglePlayback(); assert(!view.playing); assert.equal(view.playbackTimer, -1);
  view.selectStep(2); assert.equal(view.replay.facelets, CubeState.fromScramble('F').facelets());
  view.togglePlayback(); assert.equal(timerDelays.get(view.playbackTimer), 750);
  tick(); assert(!view.playing); assert.equal(view.currentStep, 3); assert.equal(view.replay.facelets, new CubeState().facelets());
  view.togglePlayback(); assert.equal(view.currentStep, 0);
  const stale = timers.get(view.playbackTimer); view.showSteps = false; view.onSheetChanged();
  assert(!view.playing); assert.equal(view.playbackTimer, -1); stale(); assert.equal(view.currentStep, 0);
  view.showSteps = true; view.togglePlayback();
  view.details = {deviceName:'GAN',initialFacelets:CubeState.fromScramble('R').facelets(),moves:["R'"],timestamps:[0]};
  view.duration = 0; view.reload(); assert(!view.playing); assert.equal(view.playbackTimer, -1);
  assert.equal(view.replay.facelets, CubeState.fromScramble('R').facelets());
  view.togglePlayback(); view.aboutToDisappear(); assert(!view.playing); assert.equal(view.playbackTimer, -1);
  assert.equal(JSON.stringify(details), original);
});

test('historical 3D replay ignores live gyro samples and cannot recalibrate a connected cube', () => {
  const {SmartCubeSnapshot, SmartCubeOrientation} = require(path.join(root, 'BleTypes.ets'));
  let recentered = 0;
  const Component = loadComponentLogic('SmartCube3D', {SmartCubeSnapshot, SmartCubeOrientation,
    RenderingContextSettings:class {}, CanvasRenderingContext2D:class {}, identityOrientation,
    smartCubeManager:{recenterOrientation:() => recentered++}});
  const view = new Component(); view.draw = () => {}; view.ready = true; view.liveOrientation = false;
  view.orientation.quaternion = {x:0,y:Math.SQRT1_2,z:0,w:Math.SQRT1_2};
  view.onOrientationChanged();
  assert.equal(view.targetOrientation.y, 0); view.resetView(); assert.equal(recentered, 0);
  view.liveOrientation = true; view.onOrientationChanged();
  assert.equal(view.targetOrientation.y, Math.SQRT1_2); view.resetView(); assert.equal(recentered, 1);
});

test('estimated step flags are isolated between cancelled and completed smart sessions', () => {
  const session = new SmartSolveSession(); session.arm('initial', '', 'GAN');
  session.accept({...evt(E.MOVE,1000),estimated:true}, false);
  assert.deepEqual(session.estimatedMoves, [true]); session.accept(evt(E.GAP,1100), false);
  assert.deepEqual(session.estimatedMoves, []);
  session.arm('initial', '', 'GAN'); session.accept(evt(E.MOVE,2000), true);
  assert.deepEqual(session.estimatedMoves, [false]);
});

test('step flags, times and replay survive preferences persistence and penalty changes', () => {
  const data = new Map();
  const source = fs.readFileSync(path.join(root, '../utils/storage.ets'), 'utf8').replace(/^import .*\r?\n/gm, '');
  const context = {exports:{}, console, ...require(path.join(root, '../models/types.ets')),
    preferences:{getPreferencesSync: () => ({getSync:(key, fallback) => data.has(key) ? data.get(key) : fallback,
      putSync:(key, value) => data.set(key, value), flushSync:() => {}})}};
  vm.runInNewContext(ts.transpileModule(source, {compilerOptions:{target:ts.ScriptTarget.ES2020,module:ts.ModuleKind.CommonJS}}).outputText, context);
  const first = new context.exports.StorageHelper(); first.init({});
  const record = {id:'steps-1', time:1000, scramble:'F R U', cubeType:'3x3', date:1000, penalty:'none', smartCube:sampleSmartDetails()};
  first.addRecord(record);
  const next = new context.exports.StorageHelper(); next.init({});
  const saved = next.getRecords('3x3')[0]; saved.penalty = '+2'; next.updateRecord(saved);
  const reloaded = JSON.parse(data.get('solve_records'))[0];
  assert.deepEqual(reloaded.smartCube, record.smartCube); assert.equal(reloaded.penalty, '+2');
  const timeline = new SmartSolveTimeline(reloaded.smartCube, reloaded.time);
  assert(timeline.replayable); assert.equal(timeline.tps, '3.00'); assert.equal(timeline.steps[2].elapsed, 1000);
});

test('3D layer transforms agree with cubie facelets for all eighteen face moves', () => {
  const mesh = createCubeMesh(new CubeState().facelets()).filter(s => s.sticker >= 0);
  const center = surface => surface.vertices.reduce((v, p) => ({ x: v.x + p.x / 4, y: v.y + p.y / 4, z: v.z + p.z / 4 }), {x:0,y:0,z:0});
  const key = (v, n) => [v.x,v.y,v.z,n.x,n.y,n.z].map(x => Math.round(x * 1000)).join(',');
  const destinations = new Map(mesh.map(s => [key(center(s), s.normal), s.sticker]));
  for (const face of 'URFDLB') for (const suffix of ['', "'", '2']) {
    const move = face + suffix, actual = [];
    for (const surface of mesh) {
      const dest = destinations.get(key(turnVector(center(surface), surface.cubie, move, 1), turnVector(surface.normal, surface.cubie, move, 1)));
      assert.notEqual(dest, undefined, move); actual[dest] = surface.color;
    }
    const expected = createCubeMesh(CubeState.fromScramble(move).facelets()).filter(s => s.sticker >= 0).map(s => s.color);
    assert.deepEqual(actual, expected, move);
  }
});
test('3D projection has 54 stickers, bounded finite vertices and correct depth ordering', () => {
  assert(!validFacelets('')); assert.deepEqual(createCubeMesh(''), []);
  const mesh = createCubeMesh(new CubeState().facelets());
  assert.equal(mesh.filter(s => s.sticker >= 0).length, 54);
  for (const [yaw,pitch] of [[-0.6,0.42],[1.3,-0.7],[3,1.2]]) {
    const polygons = projectCube(mesh, yaw, pitch, 400, 220, 'R', 0.5);
    assert(polygons.length > 0);
    polygons.forEach((p,i) => {
      if (i) assert(p.depth >= polygons[i-1].depth);
      p.points.forEach(v => { assert(Number.isFinite(v.x) && Number.isFinite(v.y)); assert(v.x >= 0 && v.x <= 400 && v.y >= 0 && v.y <= 220); });
    });
  }
});

test('3D projection applies layer turns before gyro rotation, including normals and face culling', () => {
  const mesh = createCubeMesh(CubeState.fromScramble('F R U').facelets());
  // A +90 Y rotation followed by +90 X independently gives (x,y,z) -> (z,x,y).
  const cycle = v => ({x:v.z,y:v.x,z:v.y});
  const q = {x:0.5,y:0.5,z:0.5,w:0.5};
  const canonical = polygons => polygons.map(p => JSON.stringify({
    sticker:p.sticker, color:p.color, depth:Math.round(p.depth * 1e6),
    points:p.points.map(v => [Math.round(v.x * 1e6), Math.round(v.y * 1e6)])
  })).sort();
  for (const move of ['', 'R', "U'", 'F2']) for (const progress of [0, 0.5, 1]) {
    const transformed = mesh.map(s => ({...s,
      vertices:s.vertices.map(v => cycle(turnVector(v, s.cubie, move, progress))),
      normal:cycle(turnVector(s.normal, s.cubie, move, progress))
    }));
    const expected = projectCube(transformed, -0.6, 0.42, 400, 220);
    const actual = projectCube(mesh, -0.6, 0.42, 400, 220, move, progress, q);
    assert.deepEqual(canonical(actual), canonical(expected));
    actual.forEach(p => p.points.forEach(v => {
      assert(Number.isFinite(v.x) && Number.isFinite(v.y)); assert(v.x >= 0 && v.x <= 400 && v.y >= 0 && v.y <= 220);
    }));
  }
});

(async () => {
  let failed = 0;
  for (const [name, run] of tests) {
    try { await run(); console.log(`PASS ${name}`); }
    catch (error) { failed++; console.error(`FAIL ${name}\n${error.stack}`); }
  }
  console.log(`${tests.length - failed}/${tests.length} tests passed`);
  global.setTimeout = realSetTimeout; global.clearTimeout = realClearTimeout;
  process.exitCode = failed ? 1 : 0;
})();
