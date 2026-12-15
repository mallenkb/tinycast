use std::path::{Path,PathBuf};
use super::super::stage::Skip;
const TOKENIZER: &str="tokenizer.json";
pub(super) const WARM_UP: &str =
    "Um, so I was going to send the notes at two thirty, actually let's meet tomorrow.";
fn compiled_name(folder: &Path, package: &str) -> Result<String, Skip> {
    use sha2::{Digest, Sha256};
    fn hash_files(path: &Path, hash: &mut Sha256) -> Result<(), String> {
        let mut entries = std::fs::read_dir(path)
            .map_err(|e| e.to_string())?
            .collect::<Result<Vec<_>, _>>()
            .map_err(|e| e.to_string())?;
        entries.sort_by_key(|e| e.file_name());
        for entry in entries {
            hash.update(entry.file_name().to_string_lossy().as_bytes());
            if entry.file_type().map_err(|e| e.to_string())?.is_dir() {
                hash_files(&entry.path(), hash)?;
            } else {
                hash.update(
                    crate::transcription::models::sha256_hex(&entry.path(), None)
                        .map_err(|e| e.to_string())?
                        .as_bytes(),
                );
            }
        }
        Ok(())
    }
    let mut hash = Sha256::new();
    hash_files(&folder.join(package), &mut hash).map_err(Skip::Failed)?;
    let digest: String = hash
        .finalize()
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect();
    let stem = package.trim_end_matches(".mlpackage");
    Ok(format!("{stem}.{}.mlmodelc", &digest[..16]))
}

pub(super) fn compiled_for(
    folder: &Path,
    package: &str,
    compile: impl FnOnce(&Path, &Path) -> Result<(), String>,
) -> Result<PathBuf, Skip> {
    if !folder.join(package).is_dir() || !folder.join(TOKENIZER).is_file() {
        return Err(Skip::NotInstalled);
    }
    let name = compiled_name(folder, package)?;
    let target = folder.join(&name);
    if target.is_dir() {
        return Ok(target);
    }
    let failed = |error: std::io::Error| {
        Skip::Failed(format!("could not compile the cleanup model: {error}"))
    };
    let lock = std::fs::File::create(folder.join(".install.lock")).map_err(failed)?;
    fs2::FileExt::lock_exclusive(&lock).map_err(failed)?;
    if target.is_dir() {
        return Ok(target);
    }
    let stem = package.trim_end_matches(".mlpackage");
    let staging = folder.join(format!(".{stem}.compiling"));
    let _ = std::fs::remove_dir_all(&staging);
    let started = std::time::Instant::now();
    if let Err(error) = compile(&folder.join(package), &staging)
        .and_then(|()| std::fs::rename(&staging, &target).map_err(|error| error.to_string()))
    {
        let _ = std::fs::remove_dir_all(&staging);
        return Err(Skip::Failed(format!(
            "could not compile the cleanup model: {error}"
        )));
    }
    tracing::info!(
        elapsed_ms = started.elapsed().as_millis() as u64,
        "the cleanup model is compiled"
    );
    // An earlier export's compiled model is never loaded again.
    for entry in std::fs::read_dir(folder).into_iter().flatten().flatten() {
        let other = entry.file_name().to_string_lossy().into_owned();
        if other != name && other.starts_with(&format!("{stem}.")) && other.ends_with(".mlmodelc") {
            let _ = std::fs::remove_dir_all(entry.path());
        }
    }
    Ok(target)
}
