import { readFileSync } from "node:fs";
import { stdout } from "node:process";
import { text } from "node:stream/consumers";
import { IncomingMessage, ServerResponse } from "node:http";
import { Agent, AgentOptions, Server, ServerOptions, RequestOptions, createServer, get } from "node:https";
import { TLSSocket } from "node:tls";

async function reply(input: owned<IncomingMessage>, output: owned<ServerResponse>): Task<void> {
    await output.end("hello");
}

function listen(count: Shared<Atomic<uint32>>): Server {
    const identity = new ServerOptions(readFileSync("old.key", "utf8"), readFileSync("old.crt", "utf8"));
    const server = createServer(move(identity), reply);
    const mark = copy(count);
    server.onSecureConnection(move(async (peer: owned<TLSSocket>): Task<void> => {
        mark.value.store(mark.value.load() + 1);
    }));
    return move(server);
}

function optionsFor(port: uint32, agent: Agent): RequestOptions {
    let options = new RequestOptions("127.0.0.1", port);
    options.servername = "localhost";
    options.ca = readFileSync("old.crt", "utf8");
    options.agent = copy(agent);
    return move(options);
}

async function send(options: RequestOptions): Task<void> {
    const client = get(options);
    const response = await client.response();
    if ((await text(move(response))) !== "hello") throw new Error("secure response");
}

async function twice(options: owned<RequestOptions>, count: owned<Shared<Atomic<uint32>>>): Task<void> {
    const previous = count.value.load();
    await send(options);
    if (count.value.load() !== previous + 1) throw new Error("reused a different policy");
    await send(options);
    if (count.value.load() !== previous + 1) throw new Error("ignored a reusable transport");
}

async function differences(port: uint32, agent: owned<Agent>, count: owned<Shared<Atomic<uint32>>>): Task<void> {
    await twice(optionsFor(port, agent), copy(count));
    for (const name of ["sni", "min", "max", "suites", "curve", "protocol", "signature", "alpn",
        "ca", "trust", "password", "cert", "key", "pfx", "host"]) {
        let options = optionsFor(port, agent);
        if (name === "sni") options.servername = "";
        if (name === "min") options.minVersion = "TLSv1.3";
        if (name === "max") options.maxVersion = "TLSv1.2";
        if (name === "suites") options.ciphers = "TLS_AES_128_GCM_SHA256";
        if (name === "curve") options.ecdhCurve = "P-256";
        if (name === "protocol") options.secureProtocol = "TLS_method";
        if (name === "signature") options.sigalgs = "ECDSA+SHA256";
        if (name === "alpn") options.alpnProtocols = ["http/1.1"];
        if (name === "ca") options.ca = readFileSync("old.crt", "utf8") + readFileSync("new.crt", "utf8");
        if (name === "trust") options.rejectUnauthorized = false;
        if (name === "password") options.passphrase = "changed";
        if (name === "cert") options.cert = readFileSync("new.crt", "utf8");
        if (name === "key") options.key = readFileSync("new.key", "utf8");
        if (name === "pfx") options.pfx = readFileSync("new.pfx");
        if (name === "host") options.hostname = "localhost";
        try {
            await twice(move(options), copy(count));
            await twice(optionsFor(port, agent), copy(count));
        } catch (error) {
            throw new Error(name + " policy: " + error.message);
        }
    }
}

async function verify(port: uint32, agent: owned<Agent>): Task<void> {
    let options = optionsFor(port, agent);
    options.ca = readFileSync("new.crt", "utf8");
    options.rejectUnauthorized = false;
    await send(options);
    options.rejectUnauthorized = true;
    try {
        await send(options);
        throw new Error("unverified socket used under stricter policy");
    } catch (error) {
        if (!error.message.startsWith("DEPTH_ZERO_SELF_SIGNED_CERT")) throw move(error);
    }
}

export async function main(): Task<void> {
    const count = new Shared<Atomic<uint32>>(new Atomic<uint32>(0));
    const first = listen(count);
    const second = listen(count);
    const address = await first.listen(0, "127.0.0.1");
    const other = await second.listen(0, "127.0.0.1");
    let limits = new AgentOptions();
    limits.keepAlive = true;
    limits.maxTotalSockets = 1;
    const agent = new Agent(limits);
    try {
        await differences(address.port, copy(agent), copy(count));
        await twice(optionsFor(other.port, agent), copy(count));
        await verify(other.port, copy(agent));
    } finally {
        agent.destroy();
    }
    await first.close();
    await second.close();
    stdout().write("ok\n");
}
