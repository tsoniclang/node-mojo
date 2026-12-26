import { createServer, request, RequestOptions, IncomingMessage, ServerResponse } from "node:http";
import { stdout } from "node:process";
import { text } from "node:stream/consumers";

export async function main(): Task<void> {
    const server = createServer();
    const subscription = server.onRequest(async (input: owned<IncomingMessage>, output: owned<ServerResponse>): Task<void> => {
        await output.end("ok");
    });
    const address = await server.listen(0, "127.0.0.1");
    const options = new RequestOptions("127.0.0.1", address.port);
    const aborted = request(options);
    { const dropped = aborted.response(); }
    const waiting = aborted.response();
    aborted.abort();
    try {
        await move(waiting);
        throw new Error("unexpected success");
    } catch (error) {
        if (!error.message.startsWith("ECONNRESET:")) throw move(error);
    }
    aborted.close();
    const client = request(options);
    const pending = client.response();
    { const second = client.response(); }
    await client.end();
    const response = await move(pending);
    if ((await text(move(response))) !== "ok") throw new Error("response missing");
    client.close();
    subscription.close();
    await server.close();
    stdout().write("response released\n");
}
