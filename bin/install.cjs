#!/usr/bin/env node
"use strict";
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");

const folder = "voltra_estragon";
const marker = ".voltra-install.json";
const packageName = "@resistdesign/voltra-estragon";
const digest = file => crypto.createHash("sha256").update(fs.readFileSync(file)).digest("hex");
const exists = file => {
  try { fs.lstatSync(file); return true; } catch (error) {
    if (error.code === "ENOENT") return false;
    throw error;
  }
};
const regular = file => exists(file) && fs.lstatSync(file).isFile();
const directory = file => exists(file) && fs.lstatSync(file).isDirectory();
const fail = message => { throw Error(message); };
const validName = file => /^(?:[A-Za-z0-9_][A-Za-z0-9_.-]*\.(?:gd|gogo|uid)|README\.md|LICENSE)$/.test(file);
const validHash = value => typeof value === "string" && /^[a-f0-9]{64}$/.test(value);

function manifest(dir) {
  const file = path.join(dir, marker);
  if (!regular(file)) fail("Missing or unsafe installation manifest: " + file);
  const data = JSON.parse(fs.readFileSync(file, "utf8"));
  if (data.package !== packageName || typeof data.version !== "string" ||
      !data.files || typeof data.files !== "object" || Array.isArray(data.files) ||
      Object.keys(data.files).length === 0 ||
      Object.entries(data.files).some(([key, value]) => !validName(key) || !validHash(value))) {
    fail("Invalid installation manifest: " + file);
  }
  return data;
}

function verify(dir, data) {
  if (!directory(dir)) fail("Expected a real directory: " + dir);
  for (const [file, hash] of Object.entries(data.files)) {
    const full = path.join(dir, file);
    if (!regular(full) || digest(full) !== hash) fail("Missing or modified toolkit file: " + full);
  }
  for (const file of fs.readdirSync(dir)) {
    if (file === marker || Object.hasOwn(data.files, file)) continue;
    if (file === "generated" && directory(path.join(dir, file))) continue;
    if (file.endsWith(".gd.uid") && Object.hasOwn(data.files, file.slice(0, -4)) &&
        regular(path.join(dir, file))) continue;
    fail("Unmanaged file in toolkit directory: " + path.join(dir, file));
  }
}

function configNotice(project) {
  const file = path.join(project, "gogo.config.json");
  if (exists(file)) {
    if (!regular(file)) fail("Unsafe gogo.config.json.");
    const data = JSON.parse(fs.readFileSync(file, "utf8"));
    if (data.version !== 1 || !Array.isArray(data.source_roots)) fail("Invalid Gogo source configuration.");
    if (!data.source_roots.includes(folder)) {
      console.log('Add "voltra_estragon" to gogo.config.json source_roots before building.');
    }
  }
}

function install() {
  const args = process.argv.slice(2);
  if (args.includes("--help")) {
    console.log("Usage: yarn voltra-estragon-install [--update] (from your Godot project root)");
  } else {
    if (args.some(arg => arg !== "--update")) fail("Unknown argument. Use --help.");
    const project = fs.realpathSync(process.cwd());
    if (!regular(path.join(project, "project.godot"))) fail("Run from a Godot project root.");
    configNotice(project);
    const source = path.join(__dirname, "..", folder);
    const destination = path.join(project, folder);
    const next = manifest(source);
    verify(source, next);
    let old = null;
    let identical = false;
    if (exists(destination)) {
      if (!directory(destination)) fail("Destination is not a real directory.");
      old = manifest(destination);
      verify(destination, old);
      identical = old.version === next.version &&
        JSON.stringify(old.files) === JSON.stringify(next.files);
      if (!identical && !args.includes("--update")) fail("Different version installed. Close Godot and rerun with --update.");
      if (!identical && old.version === next.version && next.version !== "0.0.0-dev") fail("Immutable version has different bytes.");
    }
    if (identical) {
      console.log("Already installed: " + next.version);
    } else {
      const staging = fs.mkdtempSync(path.join(project, ".voltra-install-"));
      let backup = null;
      try {
        for (const file of Object.keys(next.files)) {
          fs.copyFileSync(path.join(source, file), path.join(staging, file), fs.constants.COPYFILE_EXCL);
        }
        fs.copyFileSync(path.join(source, marker), path.join(staging, marker), fs.constants.COPYFILE_EXCL);
        if (old) {
          // Preserve Godot-assigned native and generated script UID identities.
          for (const file of Object.keys(next.files)) {
            if (file.endsWith(".gd")) {
              const uid = file + ".uid";
              if (!Object.hasOwn(next.files, uid) && regular(path.join(destination, uid))) {
                fs.copyFileSync(path.join(destination, uid), path.join(staging, uid));
              }
            }
            if (file.endsWith(".gogo")) {
              const uid = file.slice(0, -5) + ".gd.uid";
              const generated = path.join(destination, "generated");
              if (directory(generated) && regular(path.join(generated, uid))) {
                fs.mkdirSync(path.join(staging, "generated"), {recursive: true});
                fs.copyFileSync(path.join(generated, uid), path.join(staging, "generated", uid));
              }
            }
          }
        }
        verify(staging, next);
        if (old) {
          backup = fs.mkdtempSync(path.join(project, ".voltra-backup-"));
          fs.renameSync(destination, path.join(backup, folder));
        }
        try {
          fs.renameSync(staging, destination);
        } catch (error) {
          if (backup && !exists(destination)) fs.renameSync(path.join(backup, folder), destination);
          throw error;
        }
        if (backup) console.log("Previous installation retained in " + backup);
        console.log("Installed " + next.package + "@" + next.version + " at " + destination);
      } finally {
        if (exists(staging)) fs.rmSync(staging, {recursive: true, force: true});
      }
    }
    console.log("Build/Play with Estragon. Do not edit the managed source directory.");
  }
}
try { install(); } catch (error) { console.error("Voltra install: " + error.message); process.exitCode = 1; }
