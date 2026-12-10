#!/usr/bin/env node

import { argv } from 'node:process'
import { say } from 'cowsay'

console.log(say({ text: argv.slice(2).join(' ') }))
