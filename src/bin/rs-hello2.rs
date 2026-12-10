use std::env;

use src::greeting::greet;

fn main() {
    let name = env::args().nth(1).unwrap_or_else(|| String::from("World"));
    println!("{}", greet(&name));
}
