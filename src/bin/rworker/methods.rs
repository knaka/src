//! The methods this worker exports over RPC, one file for each under methods/, each registering its methods with `rpc_method!`. Every file there is taken in, so adding one is enough to add a method.

automod::dir!("src/bin/rworker/methods");
