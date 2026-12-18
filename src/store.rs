use anyhow::{Context, Result, ensure};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{
    env,
    fs::{self, File},
    io::{Read, Write},
    path::{Path, PathBuf},
};

const REVISION: &str = "54e728bc1eaa755c71c825240fd751088f534d08";

struct Model {
    name: &'static str,
    format: &'static str,
    extension: &'static str,
    bytes: u64,
    sha256: &'static str,
}

#[cfg(target_os = "macos")]
const MODEL: Model = Model {
    name: "openwhispr-ribbon-1-clean-coreml",
    format: "coreml",
    extension: "zip",
    bytes: 555_989_755,
    sha256: "314ec54016f7e34c4ee6e9360b03312b1deb10dbd45a680384e0e22d24a07408",
};
#[cfg(not(target_os = "macos"))]
const MODEL: Model = Model {
    name: "sherpa-onnx-ribbon-1-clean-hybrid-int8",
    format: "onnx",
    extension: "tar.bz2",
    bytes: 508_476_137,
    sha256: "a54417bd25b97572cf54699f306ad8e3cbddd0d3fb33dbc5ef271eb912e9e44e",
};

pub fn root() -> Result<PathBuf> {
    if let Some(path) = env::var_os("STEN_MODEL_DIR") {
        return Ok(path.into());
    }
    let app = if cfg!(target_os = "linux") {
        "sten"
    } else {
        "Sten"
    };
    let data = dirs::data_local_dir().context("No user data directory")?;
    let root = data.join(app).join("models");
    // Existing hosts installed this exact Core ML revision before the rename.
    #[cfg(target_os = "macos")]
    if !directory(&root).exists() {
        let old = data.join("Quill Speech/models");
        if installed(&directory(&old)) {
            return Ok(old);
        }
    }
    Ok(root)
}

pub fn directory(root: &Path) -> PathBuf {
    root.join(format!("{}-{REVISION}", MODEL.name))
}

#[derive(Deserialize)]
struct Manifest {
    files: Vec<Entry>,
}
#[derive(Deserialize)]
struct Entry {
    path: String,
    size: u64,
}

// Catch missing or truncated files without hashing the entire model on startup.
pub fn installed(dir: &Path) -> bool {
    if fs::read_to_string(dir.join(".sha256")).as_deref().ok() != Some(MODEL.sha256) {
        return false;
    }
    let Some(manifest) = fs::read(dir.join("manifest.json"))
        .ok()
        .and_then(|data| serde_json::from_slice::<Manifest>(&data).ok())
    else {
        return false;
    };
    !manifest.files.is_empty()
        && manifest.files.iter().all(|entry| {
            dir.join(&entry.path)
                .metadata()
                .is_ok_and(|meta| meta.is_file() && meta.len() == entry.size)
        })
}

pub fn install(root: &Path, dir: &Path) -> Result<()> {
    fs::create_dir_all(root)?;
    let lock = File::options()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(root.join(".install.lock"))?;
    lock.lock().context("Cannot lock the shared model store")?;
    let stage = root.join(".install");
    if stage.try_exists()? {
        fs::remove_dir_all(&stage)?;
    }
    if installed(dir) {
        return Ok(());
    }
    fs::create_dir(&stage)?;
    let result = stage_model(&stage, dir);
    let _ = fs::remove_dir_all(&stage);
    result
}

fn stage_model(stage: &Path, dir: &Path) -> Result<()> {
    let archive = stage.join("ribbon");
    download(&archive)?;
    let file = File::open(archive)?;
    #[cfg(target_os = "macos")]
    zip::ZipArchive::new(file)?.extract(stage)?;
    #[cfg(not(target_os = "macos"))]
    tar::Archive::new(bzip2::read::BzDecoder::new(file)).unpack(stage)?;
    let ready = stage.join(MODEL.name);
    #[cfg(not(target_os = "macos"))]
    {
        // The upstream ONNX manifest describes Verbatim, not Clean.
        let mut files = Vec::new();
        for path in [
            "encoder.int8.onnx",
            "decoder.int8.onnx",
            "joiner.int8.onnx",
            "tokens.txt",
            "bpe.vocab",
        ] {
            let size = ready.join(path).metadata()?.len();
            files.push(serde_json::json!({"path":path,"size":size}));
        }
        fs::write(
            ready.join("manifest.json"),
            serde_json::to_vec(&serde_json::json!({"files":files}))?,
        )?;
    }
    fs::write(ready.join(".sha256"), MODEL.sha256)?;
    ensure!(installed(&ready), "Incomplete model installation");
    if dir.try_exists()? {
        fs::remove_dir_all(dir)?;
    }
    fs::rename(ready, dir)?;
    Ok(())
}

fn download(archive: &Path) -> Result<()> {
    let url = format!(
        "https://huggingface.co/OpenWhispr/ribbon-1/resolve/{REVISION}/{}/{}.{}",
        MODEL.format, MODEL.name, MODEL.extension
    );
    let mut input = ureq::get(url)
        .config()
        .timeout_per_read(Some(std::time::Duration::from_secs(90)))
        .build()
        .call()?
        .into_body()
        .into_reader();
    let mut output = File::create(archive)?;
    let mut hash = Sha256::new();
    let mut buf = vec![0; 1024 * 1024];
    let mut total = 0;
    loop {
        let count = input.read(&mut buf)?;
        if count == 0 {
            break;
        }
        let prev = total * 100 / MODEL.bytes;
        total += count as u64;
        ensure!(total <= MODEL.bytes, "Oversized Ribbon download");
        output.write_all(&buf[..count])?;
        hash.update(&buf[..count]);
        let progress = total * 100 / MODEL.bytes;
        if progress != prev {
            println!(r#"{{"progress":{progress}}}"#);
        }
    }
    ensure!(
        total == MODEL.bytes && hex::encode(hash.finalize()) == MODEL.sha256,
        "Ribbon download failed its SHA-256 check"
    );
    Ok(())
}
