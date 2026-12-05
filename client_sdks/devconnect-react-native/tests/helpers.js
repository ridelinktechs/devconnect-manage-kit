/** Protocol features a v2 desktop announces in `server:hello`. */
const CAPABILITIES = ['heartbeat', 'pairing', 'correlation', 'ack', 'breakpoints', 'chunk'];

/** Delivers a message to DevConnect's socket the way the desktop does. */
function fromDesktop(socket, type, payload = {}, extra = {}) {
  socket.onmessage({ data: JSON.stringify({ id: extra.id ?? `cmd-${Math.random()}`, type, payload, ...extra }) });
}

/** The desktop's first message on a new connection; without a pairing code DevConnect is then connected. */
function hello(socket, payload = {}) {
  fromDesktop(socket, 'server:hello', { version: '2.0.0', machineId: 'test-machine', capabilities: CAPABILITIES, ...payload });
}

module.exports = { CAPABILITIES, fromDesktop, hello };
