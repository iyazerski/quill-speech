use serde_json::{Value, json};
use std::{
    fs,
    io::{BufRead, BufReader, Write},
    process::{ChildStdin, Command, Stdio},
};

fn sten() -> Command {
    Command::new(env!("CARGO_BIN_EXE_sten"))
}

#[test]
fn offline_without_model() {
    let run = |mode: &str| {
        sten()
            .env("STEN_MODEL_DIR", "target/nonexistent-store")
            .arg(mode)
            .output()
            .unwrap()
    };
    assert_eq!(run("status").stdout, b"{\"installed\":false}\n");
    assert!(!run("serve").status.success());
}

fn send(input: &mut ChildStdin, audio: &[u8], rate: Option<u32>, terms: &[&str]) {
    let header =
        serde_json::to_vec(&json!({"bytes":audio.len(),"sampleRate":rate,"vocabulary":terms}))
            .unwrap();
    input
        .write_all(&(header.len() as u32).to_be_bytes())
        .unwrap();
    input.write_all(&header).unwrap();
    input.write_all(audio).unwrap();
}

fn install_if_missing() {
    if sten().arg("status").output().unwrap().stdout == b"{\"installed\":true}\n" {
        return;
    }
    assert!(
        std::env::var_os("STEN_MODEL_DIR").is_some(),
        "Set an isolated STEN_MODEL_DIR before downloading weights"
    );
    let installers = [0, 1].map(|_| {
        sten()
            .arg("install")
            .stdout(Stdio::piped())
            .spawn()
            .unwrap()
    });
    let logs = installers.map(|child| {
        let result = child.wait_with_output().unwrap();
        assert!(result.status.success());
        let log = String::from_utf8(result.stdout).unwrap();
        assert!(log.ends_with("{\"installed\":true}\n"));
        log
    });
    assert_eq!(
        logs.iter().filter(|s| s.contains("\"progress\"")).count(),
        1
    );
}

#[test]
#[ignore = "requires scripts/fixtures.sh and downloads Ribbon into STEN_MODEL_DIR"]
fn worker_recovers_and_switches_languages() {
    install_if_missing();
    let mut child = sten()
        .arg("serve")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let mut input = child.stdin.take().unwrap();
    let mut lines = BufReader::new(child.stdout.take().unwrap()).lines();
    let mut read = || serde_json::from_str::<Value>(&lines.next().unwrap().unwrap()).unwrap();
    assert_eq!(read(), json!({"ready":1}));
    send(&mut input, &[0], Some(16000), &[]);
    assert!(read()["error"].is_string());
    send(
        &mut input,
        &fs::read(".build/fixtures/english.pcm").unwrap(),
        Some(48000),
        &["Codex"],
    );
    let english = read();
    let text = english["text"].as_str().unwrap();
    assert!(
        text.contains("recordings") && text.contains("Codex"),
        "{text}"
    );
    send(
        &mut input,
        &fs::read(".build/fixtures/spanish.mp4").unwrap(),
        None,
        &[],
    );
    let spanish = read();
    assert!(
        spanish["text"].as_str().unwrap().contains("quiero"),
        "{spanish}"
    );
    drop(input);
    assert!(child.wait().unwrap().success());
}
