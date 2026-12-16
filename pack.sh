#!/bin/bash
set -eu
node_modules/.bin/esbuild agent.mjs --bundle --format=esm --platform=node --target=node24 --outfile=.build/agent.mjs --metafile=.build/modules.json --banner:js="import {createRequire as makeRequire} from 'node:module';const require=makeRequire(import.meta.url);"
