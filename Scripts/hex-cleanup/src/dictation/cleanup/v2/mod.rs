mod atoms;
mod bpe;
mod clock;
mod crf;
mod decode;
mod itn;
mod post;
mod runtime;
mod safety;
mod v3;

use super::guard::ProtectedTerms;
use serde::Deserialize;
use std::ffi::{CStr, CString, c_char, c_void};
use std::path::Path;
use std::time::{Duration, Instant};
use v3::{config::Asr, runtime::Runtime};

#[derive(Deserialize)]
struct Request {
    text: String,
    asr: Asr,
    protected_terms: Vec<String>,
    #[serde(default)]
    screen_terms: Vec<String>,
    casual: bool,
}

fn render(model: &Runtime, input: Request, deadline: Instant) -> Result<String, String> {
    if crate::dictation::numbers::numbers_only(&input.text) { return Ok(input.text); }
    let saved = input.protected_terms.iter().map(String::as_str);
    let screen = input.screen_terms.iter().map(String::as_str);
    let terms = ProtectedTerms::new(saved.clone().chain(screen.clone()));
    let compounds = post::CompoundVocabulary::with_screen(saved, screen);
    let mut lines = Vec::new();
    for line in input.text.split('\n') {
        if line.trim().is_empty() {
            lines.push(line.to_owned());
            continue;
        }
        let atoms = atoms::Atoms::new(line);
        let logits = model.score(&atoms.model_words(), input.asr, input.casual, Some(deadline))?;
        let (rendered, _, _) = v3::decode(&atoms, &logits, &model.config, input.asr, &terms)?;
        lines.push(compounds.join(&rendered));
    }
    Ok(post::normalize_developer_tokens(&post::align_email_handles(
        &post::normalize_mixed_dot_emails(&lines.join("\n")),
    )))
}

// The Swift worker exclusively owns this handle and gives it back once at unload.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinycast_hex_load(directory: *const c_char) -> *mut c_void {
    let path = unsafe { CStr::from_ptr(directory) };
    path.to_str().ok().and_then(|path| Runtime::load(Path::new(path)).ok())
        .map_or(std::ptr::null_mut(), |model| Box::into_raw(Box::new(model)).cast())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinycast_hex_clean(model: *const c_void, json: *const c_char, nanos: u64) -> *mut c_char {
    let deadline = Instant::now() + Duration::from_nanos(nanos);
    let model = unsafe { &*model.cast::<Runtime>() };
    let bytes = unsafe { CStr::from_ptr(json) }.to_bytes();
    serde_json::from_slice(bytes).ok().and_then(|request| render(model, request, deadline).ok())
        .and_then(|text| CString::new(serde_json::to_vec(&text).ok()?).ok())
        .map_or(std::ptr::null_mut(), CString::into_raw)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinycast_hex_unload(model: *mut c_void) {
    drop(unsafe { Box::from_raw(model.cast::<Runtime>()) });
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinycast_hex_free(output: *mut c_char) {
    drop(unsafe { CString::from_raw(output) });
}
