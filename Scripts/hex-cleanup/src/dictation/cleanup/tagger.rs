#[cfg(target_os = "macos")]
pub(super) use core_ml::{Loaded, compile, load, take_error};

/// Core ML on the CPU, behind the C bridge in `cleanup_tagger.swift`.
#[cfg(target_os = "macos")]
mod core_ml {
    use std::ffi::{CStr, CString, c_char, c_void};
    use std::path::Path;
    use std::ptr::{self, NonNull};

    unsafe extern "C" {
        fn hex_cleanup_tagger_compile(
            package: *const c_char,
            compiled: *const c_char,
            error: *mut *mut c_char,
        ) -> bool;
        fn hex_cleanup_tagger_load(compiled: *const c_char, error: *mut *mut c_char)
        -> *mut c_void;
        fn hex_cleanup_tagger_release(tagger: *mut c_void);
        fn hex_cleanup_tagger_free_string(string: *mut c_char);
    }

    /// One loaded Core ML model, freed when dropped.
    pub(in crate::dictation::cleanup) struct Loaded(NonNull<c_void>);

    // SAFETY: The model is only ever run and freed by the thread that holds
    // it, one call at a time, and Core ML models are not tied to the thread
    // that loaded them.
    unsafe impl Send for Loaded {}

    impl Loaded {
        /// The bridge's handle, for a call that borrows the model.
        pub(in crate::dictation::cleanup) fn as_ptr(&self) -> *mut c_void {
            self.0.as_ptr()
        }
    }

    impl Drop for Loaded {
        fn drop(&mut self) {
            // SAFETY: The pointer came from `hex_cleanup_tagger_load` and is
            // given back exactly once.
            unsafe { hex_cleanup_tagger_release(self.0.as_ptr()) };
        }
    }

    /// Loads the compiled model at `compiled`, restricted to the CPU.
    pub(in crate::dictation::cleanup) fn load(compiled: &Path) -> Result<Loaded, String> {
        let path = c_path(compiled)?;
        let mut error = ptr::null_mut();
        // SAFETY: The path outlives the call and the bridge writes only
        // `error`.
        let loaded = unsafe { hex_cleanup_tagger_load(path.as_ptr(), &mut error) };
        NonNull::new(loaded)
            .map(Loaded)
            .ok_or_else(|| take_error(error))
    }

    /// Compiles the package at `package` into a compiled model at
    /// `compiled`, which must not exist.
    pub(in crate::dictation::cleanup) fn compile(
        package: &Path,
        compiled: &Path,
    ) -> Result<(), String> {
        let (package, compiled) = (c_path(package)?, c_path(compiled)?);
        let mut error = ptr::null_mut();
        // SAFETY: Both paths outlive the call and the bridge writes only
        // `error`.
        let done =
            unsafe { hex_cleanup_tagger_compile(package.as_ptr(), compiled.as_ptr(), &mut error) };
        if done { Ok(()) } else { Err(take_error(error)) }
    }

    fn c_path(path: &Path) -> Result<CString, String> {
        let path = path
            .to_str()
            .ok_or("the cleanup model's path is not valid UTF-8")?;
        CString::new(path).map_err(|error| error.to_string())
    }

    /// The bridge's error message, given back to it.
    pub(in crate::dictation::cleanup) fn take_error(error: *mut c_char) -> String {
        if error.is_null() {
            return "the cleanup model failed".into();
        }
        // SAFETY: The bridge returns NUL-terminated strings from `strdup`.
        let message = unsafe { CStr::from_ptr(error) }
            .to_string_lossy()
            .into_owned();
        // SAFETY: Ownership returns to the bridge allocator exactly once.
        unsafe { hex_cleanup_tagger_free_string(error) };
        message
    }
}
