use anyhow::{Result, ensure};
use std::{
    ffi::{CStr, CString, c_char, c_void},
    os::unix::ffi::OsStrExt,
    path::Path,
    ptr::NonNull,
};

unsafe extern "C" {
    fn sten_load(path: *const c_char, error: *mut *mut c_char) -> *mut c_void;
    fn sten_transcribe(
        handle: *mut c_void,
        samples: *const f32,
        count: usize,
        terms: *const c_char,
        error: *mut *mut c_char,
    ) -> *mut c_char;
    fn sten_release(handle: *mut c_void);
    fn free(ptr: *mut c_void);
}

pub struct Backend(NonNull<c_void>);

// Both strings returned by the Swift adapter are allocated with strdup.
fn take(ptr: NonNull<c_char>) -> String {
    unsafe {
        let value = CStr::from_ptr(ptr.as_ptr()).to_string_lossy().into_owned();
        free(ptr.as_ptr().cast());
        value
    }
}

fn call<T>(invoke: impl FnOnce(*mut *mut c_char) -> *mut T) -> Result<NonNull<T>> {
    let mut error = std::ptr::null_mut();
    let value = invoke(&mut error);
    NonNull::new(value).ok_or_else(|| {
        anyhow::anyhow!(
            "{}",
            NonNull::new(error)
                .map(take)
                .unwrap_or_else(|| "Core ML failed".into())
        )
    })
}

impl Backend {
    pub fn load(path: &Path) -> Result<Self> {
        let path = CString::new(path.as_os_str().as_bytes())?;
        call(|err| unsafe { sten_load(path.as_ptr(), err) }).map(Self)
    }

    pub fn transcribe(&mut self, samples: &[f32], terms: &[String]) -> Result<String> {
        ensure!(!samples.is_empty(), "Empty recording");
        let terms = CString::new(serde_json::to_vec(terms)?)?;
        call(|err| unsafe {
            sten_transcribe(
                self.0.as_ptr(),
                samples.as_ptr(),
                samples.len(),
                terms.as_ptr(),
                err,
            )
        })
        .map(take)
    }
}

impl Drop for Backend {
    fn drop(&mut self) {
        unsafe { sten_release(self.0.as_ptr()) }
    }
}
