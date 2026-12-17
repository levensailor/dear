// Re-export the development schema and compare it with Schema.ckdb.
// Management token only. This does not import and does not touch production.

import { readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { createConfiguration } from "@apple/cktool.target.nodejs";

const { CKEnvironment, PromisesApi } = createRequire(import.meta.url)("@apple/cktool.database") as typeof import("@apple/cktool.database");

function requireEnv(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`Missing required environment variable: ${name}`);
  return value;
}

const configuration = createConfiguration();
const api = new PromisesApi({
  configuration,
  security: {
    ManagementTokenAuth: requireEnv("CKTOOL_MGMT_TOKEN"),
  },
});

const response = await api.exportSchema({
  teamId: requireEnv("CLOUDKIT_TEAM_ID"),
  containerId: requireEnv("CLOUDKIT_CONTAINER_ID"),
  environment: CKEnvironment.DEVELOPMENT,
});
const exported = Buffer.from(await response.result.arrayBuffer()).toString("utf8");
const checkedIn = await readFile(new URL("./Schema.ckdb", import.meta.url), "utf8");
if (exported !== checkedIn) {
  console.error("Development schema does not match cloudkit/Schema.ckdb");
  process.exitCode = 1;
} else {
  console.log("Development schema matches cloudkit/Schema.ckdb");
}
