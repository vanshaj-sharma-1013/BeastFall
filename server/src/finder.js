import dgram from 'node:dgram';

export const FINDER_PORT = 8079;

/** Answers test apps on phones in the same Wi-Fi that look for this PC (see online/finder.gd). */
export function answerFinders(apiPort, port = FINDER_PORT) {
  const socket = dgram.createSocket({ type: 'udp4', reuseAddr: true });
  socket.on('message', (text, from) => {
    if (text.toString() === 'beastfall?') socket.send(`beastfall ${apiPort}`, from.port, from.address);
  });
  socket.on('error', (error) => {
    console.error(`Phones cannot find this PC by themselves: ${error.message}`);
    socket.close();
  });
  socket.bind(port);
  return socket;
}
