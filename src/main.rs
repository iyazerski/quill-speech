mod audio;
#[cfg_attr(target_os = "macos", path = "backend/coreml.rs")]
#[cfg_attr(not(target_os = "macos"), path = "backend/onnx.rs")]
mod backend;
mod store;
mod worker;

use anyhow::{Context, Result, bail, ensure};
use backend::Backend;
use std::{env, fs::File, path::Path};

fn main() {
    if let Err(error) = run() {
        eprintln!("sten: {error:#}");
        std::process::exit(1);
    }
}

fn run() -> Result<()> {
    let mut args = env::args_os().skip(1);
    let command = args.next();
    let root = store::root()?;
    let directory = store::directory(&root);
    match command.as_deref().and_then(|s| s.to_str()) {
        Some("install") => {
            store::install(&root, &directory)?;
            println!(r#"{{"installed":true}}"#);
        }
        Some("status") => println!(r#"{{"installed":{}}}"#, store::installed(&directory)),
        Some(mode @ ("serve" | "transcribe")) => {
            ensure!(store::installed(&directory), "Run sten install first");
            let mut backend = Backend::load(&directory)?;
            if mode == "serve" {
                worker::serve(&mut backend)?;
            } else {
                let path = args.next().context("Missing audio file")?;
                let samples = audio::decode(Box::new(File::open(Path::new(&path))?), false)?;
                let terms = args
                    .map(|s| s.to_string_lossy().into_owned())
                    .collect::<Vec<_>>();
                println!("{}", backend.transcribe(&samples, &terms)?);
            }
        }
        _ => bail!("Usage: sten install | status | serve | transcribe FILE [TERM ...]"),
    }
    Ok(())
}
