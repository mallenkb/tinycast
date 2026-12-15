// Selected modules of anomalyco/hex at 04c89c860ea0da45e2e8f349cf4646582aceedb4.
#![allow(dead_code)]
mod accessibility;
mod dictation {
    mod numbers;
    pub(crate) mod screen_vocabulary;
    mod short_terms;
    mod cleanup {
        mod guard;
        mod tagger;
        mod stage {
            #[derive(Debug)]
            pub(super) enum Skip { NotInstalled, Failed(String) }
        }
        mod v2;
    }
}

mod transcription {
    pub(crate) mod cjk_spacing;
    pub(crate) mod models {
        use sha2::{Digest, Sha256};
        use std::{fs, io::{self, Read}, path::Path};
        pub(crate) fn sha256_hex(path: &Path, _: Option<()>) -> io::Result<String> {
            let mut hash = Sha256::new();
            let mut file = fs::File::open(path)?;
            let mut block = [0; 65536];
            loop {
                let n = file.read(&mut block)?;
                if n == 0 { break; }
                hash.update(&block[..n]);
            }
            Ok(hash.finalize().iter().map(|b| format!("{b:02x}")).collect())
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn tinycast_hex_window_terms(pid: i32, known_json: *const std::ffi::c_char) -> *mut std::ffi::c_char {
    use std::ffi::{CStr, CString};
    let known: Vec<String> = match serde_json::from_slice(unsafe { CStr::from_ptr(known_json) }.to_bytes()) {
        Ok(terms) => terms,
        Err(_) => return std::ptr::null_mut(),
    };
    let docs = accessibility::focused_document_names(pid);
    let text = accessibility::focused_window_text(pid).unwrap_or_default();
    let terms = dictation::screen_vocabulary::extract_with_documents(&docs, &text, &known);
    serde_json::to_vec(&terms).ok().and_then(|bytes| CString::new(bytes).ok())
        .map_or(std::ptr::null_mut(), CString::into_raw)
}
