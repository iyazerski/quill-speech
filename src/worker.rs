use crate::{Backend, audio};
use anyhow::{Result, ensure};
use serde::Deserialize;
use serde_json::json;
use std::io::{self, Read, Write};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Request {
    bytes: usize,
    sample_rate: Option<usize>,
    vocabulary: Vec<String>,
}

pub fn serve(backend: &mut Backend) -> Result<()> {
    let mut input = io::stdin().lock();
    let mut output = io::stdout().lock();
    writeln!(output, r#"{{"ready":1}}"#)?;
    output.flush()?;

    // Only EOF between requests is clean. Never try to resync on binary audio.
    let mut size = [0; 4];
    while input.read(&mut size[..1])? != 0 {
        input.read_exact(&mut size[1..])?;
        let len = u32::from_be_bytes(size) as usize;
        ensure!((1..=65536).contains(&len), "Invalid header size");
        let mut header = vec![0; len];
        input.read_exact(&mut header)?;
        let request: Request = serde_json::from_slice(&header)?;
        ensure!(
            (1..=32 * 1024 * 1024).contains(&request.bytes),
            "Invalid audio size"
        );
        let mut data = vec![0; request.bytes];
        input.read_exact(&mut data)?;

        let result = audio::recording(data, request.sample_rate)
            .and_then(|samples| backend.transcribe(&samples, &request.vocabulary));
        let reply = match result {
            Ok(text) => json!({"text":text}),
            Err(error) => json!({"error":error.to_string()}),
        };
        writeln!(output, "{reply}")?;
        output.flush()?;
    }
    Ok(())
}
