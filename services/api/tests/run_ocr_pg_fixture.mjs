import net from "node:net";
import {readFile,readdir} from "node:fs/promises";
import {createRequire} from "node:module";
import {join} from "node:path";
import {spawn} from "node:child_process";

const packageDirectory = process.env.HANYU_PG_TEST_DIR;
const python = process.env.HANYU_TEST_PY || "python";
const pattern = process.argv[2] || "test*.py";
if (!packageDirectory) {
  throw new Error("Set HANYU_PG_TEST_DIR to the temporary npm package directory.");
}
const require = createRequire(join(packageDirectory, "fixture.cjs"));
const {PGlite} = require("@electric-sql/pglite");
const {PGLiteSocketServer} = require("@electric-sql/pglite-socket");
const fixtures = [];
async function startFixture() {
  const probe = net.createServer();
  await new Promise((resolve, reject) => {
    probe.once("error", reject);
    probe.listen(0, "127.0.0.1", resolve);
  });
  const {port} = probe.address();
  await new Promise((resolve) => probe.close(resolve));

  const db = await PGlite.create();
  const fixture = {db};
  fixtures.push(fixture);
  await db.exec(`
    CREATE ROLE anon NOLOGIN;
    CREATE ROLE authenticated NOLOGIN;
    CREATE SCHEMA auth;
    CREATE SCHEMA storage;
    CREATE TABLE auth.users (id uuid PRIMARY KEY);
    CREATE TABLE auth.sessions (id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES auth.users);
    CREATE TABLE storage.buckets (
      id text PRIMARY KEY, name text NOT NULL, public boolean NOT NULL,
      file_size_limit bigint, allowed_mime_types text[]
    );
    CREATE TABLE storage.objects (id uuid PRIMARY KEY, bucket_id text NOT NULL);
    ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;
  `);
  const directory = new URL("../../../supabase/migrations/", import.meta.url);
  const migrations = (await readdir(directory)).filter(name => /^\d+_.*\.sql$/.test(name)).sort();
  for (const name of migrations) {
    // Exercise the upgrade with pre-editorial data on this disposable database only.
    if (name === "202612190001_admin_vocabulary_paths.sql") {
      await db.exec(`
        INSERT INTO app.vocabulary_path_lessons (id, revision, hsk_level, title, position, reviewed_at, published)
          VALUES ('legacy-path-fixture', 1, 4, 'Old revision', 1, now(), false),
                 ('legacy-path-fixture', 2, 4, 'Unreleased', 2, null, false);
        INSERT INTO app.vocabulary (id, hanzi, reading_key, sense_id)
          VALUES ('00000000-0000-4000-9000-000000000011', '书', 'shu1', gen_random_uuid());
        INSERT INTO app.vocabulary_revisions
          (entry_id,revision,pinyin_display,vietnamese,source_name,source_external_id,source_version,license,content_hash)
          VALUES ('00000000-0000-4000-9000-000000000011',1,'shū','sách','legacy','book','1','fixture',repeat('a',64));
      `);
    }
    await db.exec(await readFile(new URL(name, directory), "utf8"));
  }
  const legacy = await db.query(`
    SELECT l.editorial_status, l.quiz_seed, r.study_details
    FROM app.vocabulary_path_lessons l CROSS JOIN app.vocabulary_revisions r
    WHERE l.id='legacy-path-fixture' AND r.entry_id='00000000-0000-4000-9000-000000000011'
    ORDER BY l.revision`);
  if (legacy.rows.length !== 2 || legacy.rows[0].editorial_status !== "withdrawn"
      || legacy.rows[1].editorial_status !== "draft"
      || legacy.rows.some(r => r.quiz_seed !== null || Object.keys(r.study_details).length !== 0)) {
    throw new Error("Migration changed legacy lessons or word revisions");
  }
  const permissions = await db.query(`
    SELECT has_column_privilege('app_api','app.vocabulary_revisions','study_details','INSERT') AS author,
           has_column_privilege('app_api','app.vocabulary_revisions','study_details','UPDATE') AS edit,
           has_column_privilege('authenticated','app.vocabulary_revisions','study_details','INSERT') AS learner,
           has_column_privilege('anon','app.vocabulary_revisions','study_details','INSERT') AS guest`);
  const access = permissions.rows[0];
  if (!access.author || access.edit || access.learner || access.guest) {
    throw new Error("Vocabulary details must remain append-only through the API");
  }
  await db.exec(`
    DELETE FROM app.vocabulary_path_lessons WHERE id='legacy-path-fixture';
    DELETE FROM app.vocabulary_revisions WHERE entry_id='00000000-0000-4000-9000-000000000011';
    DELETE FROM app.vocabulary WHERE id='00000000-0000-4000-9000-000000000011';
  `);
  console.log("Backend migrations and legacy content upgrade verified on local PGlite fixture");

  fixture.server = new PGLiteSocketServer({db, port, host:"127.0.0.1", maxConnections:16});
  await fixture.server.start();
  return `postgresql://postgres@127.0.0.1:${port}/postgres?sslmode=disable`;
}

try {
  const mainUrl = await startFixture();
  // Publishing all six levels consumes unique slots needed by the editor tests.
  const bundleUrl = process.env.HANYU_DEV_EXAM_MANIFEST ? await startFixture() : "";
  process.exitCode = await new Promise((resolve, reject) => {
    const child = spawn(python, ["-m", "unittest", "discover", "-s", "tests", "-p", pattern, "-v"], {
      cwd: new URL("../", import.meta.url),
      stdio: "inherit",
      env: {
        ...process.env,
        HANYU_TEST_DATABASE_URL: mainUrl,
        HANYU_BUNDLE_TEST_DATABASE_URL: bundleUrl,
      },
      windowsHide: true,
    });
    child.once("error", reject);
    child.once("close", (code) => resolve(code ?? 1));
  });
} finally {
  for (const {server, db} of fixtures.reverse()) {
    if (server) await server.stop();
    await db.close();
  }
}
