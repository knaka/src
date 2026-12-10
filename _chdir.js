// Change to the directory given as the first argument, then run the script given as the second with the rest of the arguments, as `node <script> <arg>...` would.

import { argv, chdir } from 'node:process'
import { pathToFileURL } from 'node:url'

const [dir, script, ...args] = argv.slice(2)
chdir(dir)
argv.splice(1, argv.length - 1, script, ...args)
await import(pathToFileURL(script).href)
