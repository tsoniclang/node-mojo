import { KeyPairOptions, generateKeyPair, pbkdf2, pbkdf2Sync } from "node:crypto";
import { Buffer } from "node:buffer";
import { stdout } from "node:process";

export async function main(): Task<void> {
    let options = new KeyPairOptions();
    options.namedCurve = "P-256";
    {
        const generation = generateKeyPair("ec", options);
        const derivation = pbkdf2(Buffer.from("password"), Buffer.from("salt"), 50000, 32, "sha256");
    }
    const pair = await generateKeyPair("ec", options);
    if (pair.publicKey.isEmpty || pair.privateKey.isEmpty) throw new Error("empty key after release");
    const password = Buffer.from("password");
    const salt = Buffer.from("salt");
    const expected = pbkdf2Sync(password, salt, 2, 32, "sha256");
    const actual = await pbkdf2(move(password), move(salt), 2, 32, "sha256");
    if (!Buffer.equals(actual, expected)) throw new Error("derivation after release");
    stdout().write("crypto released\n");
}
