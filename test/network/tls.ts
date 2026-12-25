import { Buffer } from "node:buffer";
import { readFileSync } from "node:fs";
import { stdout } from "node:process";
import { connect, createServer, ConnectOptions, ServerOptions, TLSSocket, SecureContext } from "node:tls";
import { setTimeout as wait } from "node:timers/promises";

function context(id: string): ServerOptions {
    return new ServerOptions(readFileSync(id + ".key", "utf8"), readFileSync(id + ".crt", "utf8"));
}

function trusted(id: string, port: uint32): ConnectOptions {
    let options = new ConnectOptions("127.0.0.1", port);
    options.ca = readFileSync(id + ".crt", "utf8");
    options.servername = "localhost";
    return move(options);
}

function inspect(socket: TLSSocket): void {
    const cert = socket.getPeerCertificate();
    if (cert === null) throw new Error("missing peer");
    stdout().write(cert.subject + "\n" + cert.issuer + "\n" + cert.subjectAltName + "\n");
    stdout().write(cert.validFrom + "\n" + cert.validTo + "\n" + cert.fingerprint256 + "\n");
}

async function collect(socket: owned<TLSSocket>, received: owned<Shared<Atomic<uint32>>>): Task<void> {
    await socket.end();
    await wait(50);
    while (true) {
        const bytes = await socket.read();
        if (bytes === null) break;
        received.value.store(received.value.load() + bytes.count);
    }
    await socket.finished();
}

async function reject(id: string, port: uint32): Task<void> {
    const untrusted = trusted(id, port);
    let attempts: Task<TLSSocket>[] = [];
    for (let i: uint32 = 0; i < 10; i += 1) attempts.add(connect(untrusted));
    while (attempts.count > 0) {
        const attempt = attempts.remove(0);
        try {
            const peer = await move(attempt);
            peer.close();
            throw new Error("accepted wrong root");
        } catch (error) {
            if (!error.message.startsWith("DEPTH_ZERO_SELF_SIGNED_CERT:")) throw move(error);
        }
    }
}

export async function main(): Task<void> {
    const received = new Shared<Atomic<uint32>>(new Atomic<uint32>(0));
    const counter = copy(received);
    const selections = new Shared<Atomic<uint32>>(new Atomic<uint32>(0));
    const selected = copy(selections);
    let options = context("old");
    options.sniCallback = move((name: string): SecureContext | null => {
        if (name !== "localhost") throw new Error("missing servername");
        selected.value.store(selected.value.load() + 1);
        return null;
    });
    const server = createServer(move(options), move((socket: owned<TLSSocket>): Task<void> => {
        return collect(move(socket), copy(counter));
    }));
    const failures = new Shared<Atomic<uint32>>(new Atomic<uint32>(0));
    const count = copy(failures);
    server.onError(move((error: Error): void => { count.value.store(count.value.load() + 1); }));
    const address = await server.listen(0, "127.0.0.1");
    await reject("new", address.port);
    while ((await server.getConnections()) !== 0) await wait(1);
    if (failures.value.load() !== 10) throw new Error("incomplete failed handshakes");
    const before = selections.value.load();
    const first = await connect(trusted("old", address.port));
    server.setSecureContext(context("new"));
    const second = await connect(trusted("new", address.port));
    inspect(first);
    inspect(second);
    if (selections.value.load() !== before + 2) throw new Error("lost SNI callback");
    await second.end();
    if ((await second.read()) !== null) throw new Error("unexpected second data");
    const size: uint32 = 50000000;
    const output = first.end(Buffer.alloc(size, 42));
    if ((await first.read()) !== null) throw new Error("expected close alert");
    await move(output);
    await first.finished();
    await reject("old", address.port);
    await server.close();
    if (failures.value.load() !== 20) throw new Error("close before final handshake error");
    if (received.value.load() !== size) throw new Error("truncated final TLS write");
}
