// Selected modules of anomalyco/hex at 04c89c860ea0da45e2e8f349cf4646582aceedb4.
#![allow(dead_code)]
mod dictation {
    mod numbers;
    mod screen_vocabulary;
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
