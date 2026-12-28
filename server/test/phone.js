/** A pretend phone for the tests, connected to a room. */
export class Phone {
  heard = [];
  waiting = [];
  closed = new Promise((done) => { this.gone = done; });

  constructor({ url, pass }) {
    this.socket = new WebSocket(url, { headers: { authorization: `Bearer ${pass}` } });
    this.socket.binaryType = 'arraybuffer';
    this.socket.onmessage = ({ data }) => {
      const message = typeof data === 'string' ? (data === 'pong' ? data : JSON.parse(data)) : Buffer.from(data);
      if (message.event === 'goodbye') {
        this.gone(message.reason);
        this.socket.close();
        return;
      }
      if (this.waiting.length) this.waiting.shift()(message);
      else this.heard.push(message);
    };
    this.socket.onclose = ({ code }) => this.gone(`closed ${code}`);
  }

  next() {
    if (this.heard.length) return Promise.resolve(this.heard.shift());
    return Promise.race([new Promise((done) => this.waiting.push(done)),
      new Promise((_, fail) => setTimeout(() => fail(new Error('heard nothing')), 3000).unref())]);
  }
}
