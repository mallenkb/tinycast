use std::collections::VecDeque;
use std::ffi::{CStr, c_char, c_void};
use std::ptr;
use std::time::{Duration, Instant};

type CfTypeRef = *const c_void;
type CfStringRef = *const c_void;
type AxUiElementRef = *const c_void;

const CF_STRING_ENCODING_UTF8: u32 = 0x0800_0100;
const MESSAGING_TIMEOUT_SECS: f32 = 0.25;

#[link(name = "ApplicationServices", kind = "framework")]
unsafe extern "C" {
    fn AXUIElementCreateApplication(pid: i32) -> AxUiElementRef;
    fn AXUIElementCopyAttributeValue(
        element: AxUiElementRef,
        attribute: CfStringRef,
        value: *mut CfTypeRef,
    ) -> i32;
    fn AXUIElementSetMessagingTimeout(element: AxUiElementRef, timeout_in_seconds: f32) -> i32;
    fn AXUIElementSetAttributeValue(
        element: AxUiElementRef,
        attribute: CfStringRef,
        value: CfTypeRef,
    ) -> i32;
    fn AXUIElementCopyParameterizedAttributeValue(
        element: AxUiElementRef,
        parameterized_attribute: CfStringRef,
        parameter: CfTypeRef,
        result: *mut CfTypeRef,
    ) -> i32;
    fn AXValueGetTypeID() -> usize;
    fn AXValueCreate(value_type: u32, value: *const c_void) -> CfTypeRef;
    fn AXValueGetValue(value: CfTypeRef, value_type: u32, value_out: *mut c_void) -> bool;
}

/// `kAXValueTypeCFRange`.
const AX_VALUE_CF_RANGE: u32 = 4;

/// `kCFNumberSInt64Type`.
const CF_NUMBER_SINT64_TYPE: isize = 4;

/// Core Foundation's `CFRange`, in UTF-16 code units.
#[repr(C)]
#[derive(Clone, Copy, Default)]
struct CfRange {
    location: isize,
    length: isize,
}

#[link(name = "CoreFoundation", kind = "framework")]
unsafe extern "C" {
    fn CFGetTypeID(value: CfTypeRef) -> usize;
    fn CFNumberGetTypeID() -> usize;
    fn CFNumberGetValue(number: CfTypeRef, kind: isize, value: *mut c_void) -> u8;
    fn CFStringGetTypeID() -> usize;
    fn CFStringGetLength(value: CfStringRef) -> isize;
    fn CFStringGetCharacters(value: CfStringRef, range: CfRange, buffer: *mut u16);
    fn CFStringGetMaximumSizeForEncoding(length: isize, encoding: u32) -> isize;
    fn CFStringGetCString(
        value: CfStringRef,
        buffer: *mut c_char,
        buffer_size: isize,
        encoding: u32,
    ) -> bool;
    fn CFStringCreateWithCString(
        allocator: *const c_void,
        string: *const c_char,
        encoding: u32,
    ) -> CfStringRef;
    fn CFURLGetTypeID() -> usize;
    fn CFURLGetString(url: CfTypeRef) -> CfStringRef;
    fn CFRelease(value: CfTypeRef);
    fn CFRetain(value: CfTypeRef) -> CfTypeRef;
    fn CFEqual(left: CfTypeRef, right: CfTypeRef) -> u8;
    fn CFArrayGetTypeID() -> usize;
    fn CFArrayGetCount(array: CfTypeRef) -> isize;
    fn CFArrayGetValueAtIndex(array: CfTypeRef, index: isize) -> CfTypeRef;
    static kCFBooleanTrue: CfTypeRef;
}

/// Sanitized document or file basenames attached to another process's focused
/// element or window (`AXFilename`, `AXDocument`), with directory components
/// stripped immediately so local folder paths never leave this reader.
pub fn focused_document_names(pid: i32) -> Vec<String> {
    let Some(application) = foreign_application(pid) else {
        return Vec::new();
    };
    let mut names = Vec::new();
    for attribute in [c"AXFocusedUIElement", c"AXFocusedWindow", c"AXMainWindow"] {
        let Some(element) = copy_element(&application, attribute) else {
            continue;
        };
        if skip_subtree(&element) {
            continue;
        }
        for field in [c"AXFilename", c"AXDocument"] {
            if let Some(raw) = copy_url(&element, field)
                && let Some(base) = crate::dictation::screen_vocabulary::document_basename(&raw)
                && !names
                    .iter()
                    .any(|existing: &String| existing.eq_ignore_ascii_case(&base))
            {
                names.push(base);
            }
        }
    }
    names
}

/// How much of a focused window Labs › Words on screen reads: elements
/// walked, depth below the window, bytes collected, characters per value,
/// and wall-clock time.
const MAX_TEXT_NODES: usize = 1_500;
const MAX_TEXT_DEPTH: usize = 40;
const MAX_TEXT_BYTES: usize = 32 * 1024;
const MAX_VALUE_CHARS: usize = 4 * 1024;
const TEXT_DEADLINE: Duration = Duration::from_millis(150);

/// The visible text of another process's focused window, for Labs › Screen
/// vocabulary: each element's visible value, title, and description,
/// breadth-first, bounded by elements, depth, bytes, and per-value size. The
/// 150 ms deadline is soft, checked between elements. A text value over 4 KB
/// contributes only its `AXVisibleCharacterRange`, and is skipped when the app
/// names none, so a document or a terminal's scrollback never fills the
/// budget. Secure text fields and their subtrees are skipped, so a password
/// never leaves the app. `None` for Hex's own window or when the tree has no
/// text.
pub fn focused_window_text(pid: i32) -> Option<String> {
    let application = foreign_application(pid)?;
    let focused = copy_element(&application, c"AXFocusedUIElement");
    let window = copy_element(&application, c"AXFocusedWindow")
        .or_else(|| copy_element(&application, c"AXMainWindow"));
    let mut queue = VecDeque::new();
    if let Some(ref field) = focused {
        queue.push_back((CfObject(unsafe { CFRetain(field.0) }), 0_usize));
    }
    if let Some(window) = window {
        let same_as_focused = focused
            .as_ref()
            .is_some_and(|field| unsafe { CFEqual(field.0, window.0) } != 0);
        if !same_as_focused {
            queue.push_back((window, 0_usize));
        }
    }
    if queue.is_empty() {
        return None;
    }
    let started = Instant::now();
    let mut text = String::new();
    let mut visited = 0_usize;
    while let Some((element, depth)) = queue.pop_front() {
        if visited >= MAX_TEXT_NODES
            || started.elapsed() >= TEXT_DEADLINE
            || text.len() >= MAX_TEXT_BYTES
        {
            break;
        }
        visited += 1;
        if skip_subtree(&element) {
            continue;
        }
        let mut full = false;
        if let Some(value) = element_value(&element) {
            full = !append_text(&mut text, &value);
        }
        if !full {
            for name in [c"AXTitle", c"AXDescription"] {
                let Some(value) = copy_string_capped(&element, name, MAX_VALUE_CHARS) else {
                    continue;
                };
                if !append_text(&mut text, &value) {
                    full = true;
                    break;
                }
            }
        }
        if full {
            break;
        }
        if depth >= MAX_TEXT_DEPTH || visited + queue.len() >= MAX_TEXT_NODES {
            continue;
        }
        let room = MAX_TEXT_NODES - visited - queue.len();
        for child in copy_elements_up_to(&element, c"AXChildren", room) {
            let already_seeded = focused
                .as_ref()
                .is_some_and(|field| unsafe { CFEqual(field.0, child.0) } != 0);
            if !already_seeded {
                queue.push_back((child, depth + 1));
            }
        }
    }
    (!text.trim().is_empty()).then_some(text)
}

fn skip_subtree(element: &CfObject) -> bool {
    matches!(copy_string(element, c"AXRole").as_deref(), Some("AXApplication" | "AXSecureTextField"))
        || copy_string(element, c"AXSubrole").as_deref() == Some("AXSecureTextField")
}

/// An element's `AXValue`. A text area can expose its whole document or a
/// terminal's scrollback there, so a value over [`MAX_VALUE_CHARS`] reads only
/// the visible character range, and is skipped when the app names none.
fn element_value(element: &CfObject) -> Option<String> {
    if let Some(characters) = copy_number(element, c"AXNumberOfCharacters")
        && characters > MAX_VALUE_CHARS as i64
    {
        let range = copy_range(element, c"AXVisibleCharacterRange")?;
        let length = range.length.clamp(0, MAX_VALUE_CHARS as isize);
        if range.location < 0 || length == 0 {
            return None;
        }
        return copy_string_for_range(
            element,
            CfRange {
                location: range.location,
                length,
            },
        );
    }
    copy_string_capped(element, c"AXValue", MAX_VALUE_CHARS)
}

/// Appends one element's text within the total byte budget. Returns whether
/// there is room for more after it.
fn append_text(text: &mut String, value: &str) -> bool {
    let room = MAX_TEXT_BYTES.saturating_sub(text.len() + 1);
    if room == 0 {
        return false;
    }
    let end = char_boundary(value, value.len().min(room));
    text.push_str(&value[..end]);
    text.push('\n');
    end == value.len() && text.len() < MAX_TEXT_BYTES
}

/// An integer attribute such as `AXNumberOfCharacters`.
fn copy_number(element: &CfObject, name: &CStr) -> Option<i64> {
    let value = copy_attribute(element, name)?;
    if unsafe { CFGetTypeID(value.0) } != unsafe { CFNumberGetTypeID() } {
        return None;
    }
    let mut number = 0_i64;
    // SAFETY: `value` is a CFNumber, and `number` is an SInt64 for the type
    // asked.
    let read = unsafe {
        CFNumberGetValue(
            value.0,
            CF_NUMBER_SINT64_TYPE,
            (&mut number as *mut i64).cast(),
        )
    };
    (read != 0).then_some(number)
}

/// A string attribute no longer than `max_chars`, checked before converting
/// it so a large document is never copied.
fn copy_string_capped(element: &CfObject, name: &CStr, max_chars: usize) -> Option<String> {
    let value = copy_attribute(element, name)?;
    if unsafe { CFGetTypeID(value.0) } != unsafe { CFStringGetTypeID() } {
        return None;
    }
    let length = unsafe { CFStringGetLength(value.0) };
    if length < 0 || length as usize > max_chars {
        return None;
    }
    cf_string(value.0)
}

/// The largest boundary of `text` at or below `at`.
fn char_boundary(text: &str, mut at: usize) -> usize {
    while at > 0 && !text.is_char_boundary(at) {
        at -= 1;
    }
    at
}

fn copy_elements_up_to(element: &CfObject, name: &CStr, limit: usize) -> Vec<CfObject> {
    let Some(array) = copy_attribute(element, name) else {
        return Vec::new();
    };
    if unsafe { CFGetTypeID(array.0) } != unsafe { CFArrayGetTypeID() } {
        return Vec::new();
    }
    let limit = isize::try_from(limit).unwrap_or(isize::MAX);
    let count = unsafe { CFArrayGetCount(array.0) }.min(limit);
    (0..count)
        .filter_map(|index| {
            // SAFETY: Get rule: the array owns the item, so it is retained
            // before the array goes.
            let item = unsafe { CFArrayGetValueAtIndex(array.0, index) };
            if item.is_null() {
                return None;
            }
            let item = CfObject(unsafe { CFRetain(item) });
            (unsafe { AXUIElementSetMessagingTimeout(item.0, MESSAGING_TIMEOUT_SECS) } == 0)
                .then_some(item)
        })
        .collect()
}

fn copy_range(element: &CfObject, name: &CStr) -> Option<CfRange> {
    let value = copy_attribute(element, name)?;
    if unsafe { CFGetTypeID(value.0) } != unsafe { AXValueGetTypeID() } {
        return None;
    }
    let mut range = CfRange::default();
    // SAFETY: `value` is an AXValue and `range` has CFRange's layout.
    unsafe {
        AXValueGetValue(
            value.0,
            AX_VALUE_CF_RANGE,
            (&mut range as *mut CfRange).cast(),
        )
    }
    .then_some(range)
}

fn copy_string_for_range(element: &CfObject, range: CfRange) -> Option<String> {
    parameterized_string(element, range)
        .and_then(|value| cf_string(value.0))
        .filter(|text| !text.is_empty())
}

fn parameterized_string(element: &CfObject, range: CfRange) -> Option<CfObject> {
    // SAFETY: AXValueCreate copies the CFRange and returns a retained object.
    let parameter = unsafe { AXValueCreate(AX_VALUE_CF_RANGE, (&range as *const CfRange).cast()) };
    if parameter.is_null() {
        return None;
    }
    let parameter = CfObject(parameter);
    let attribute = CfObject(cf_string_literal(c"AXStringForRange")?);
    let mut value = ptr::null();
    let status = unsafe {
        AXUIElementCopyParameterizedAttributeValue(element.0, attribute.0, parameter.0, &mut value)
    };
    (status == 0 && !value.is_null()).then(|| CfObject(value))
}

struct CfObject(CfTypeRef);

impl Drop for CfObject {
    fn drop(&mut self) {
        unsafe { CFRelease(self.0) };
    }
}

/// The Accessibility application element for another process, never for
/// Hex's own: its window serves that tree from the same runtime its main
/// thread updates, so a read from the foreground-context thread (or Smart
/// spacing) while an update runs can panic and take Hex down (#1402).
fn foreign_application(pid: i32) -> Option<CfObject> {
    if pid == std::process::id() as i32 {
        return None;
    }
    // SAFETY: AXUIElementCreateApplication returns a retained Core Foundation object.
    bounded_element(unsafe { AXUIElementCreateApplication(pid) })
}

fn bounded_element(element: AxUiElementRef) -> Option<CfObject> {
    if element.is_null() {
        return None;
    }
    let element = CfObject(element);
    (unsafe { AXUIElementSetMessagingTimeout(element.0, MESSAGING_TIMEOUT_SECS) } == 0)
        .then_some(element)
}

fn copy_attribute(element: &CfObject, name: &CStr) -> Option<CfObject> {
    let attribute = CfObject(cf_string_literal(name)?);
    let mut value = ptr::null();
    let status = unsafe { AXUIElementCopyAttributeValue(element.0, attribute.0, &mut value) };
    // `then`, not `then_some`: dropping a `CfObject(null)` would CFRelease(NULL).
    (status == 0 && !value.is_null()).then(|| CfObject(value))
}

fn copy_element(element: &CfObject, name: &CStr) -> Option<CfObject> {
    let child = copy_attribute(element, name)?;
    (unsafe { AXUIElementSetMessagingTimeout(child.0, MESSAGING_TIMEOUT_SECS) } == 0)
        .then_some(child)
}

fn copy_string(element: &CfObject, name: &CStr) -> Option<String> {
    let value = copy_attribute(element, name)?;
    cf_string(value.0)
}

fn copy_url(element: &CfObject, name: &CStr) -> Option<String> {
    let value = copy_attribute(element, name)?;
    if unsafe { CFGetTypeID(value.0) } != unsafe { CFURLGetTypeID() } {
        return cf_string(value.0);
    }
    // SAFETY: CFURLGetString follows the Get rule; `value` keeps it alive.
    let string = unsafe { CFURLGetString(value.0) };
    (!string.is_null()).then(|| cf_string(string)).flatten()
}

fn cf_string_literal(value: &CStr) -> Option<CfStringRef> {
    let string =
        unsafe { CFStringCreateWithCString(ptr::null(), value.as_ptr(), CF_STRING_ENCODING_UTF8) };
    (!string.is_null()).then_some(string)
}

fn cf_string(value: CfTypeRef) -> Option<String> {
    if unsafe { CFGetTypeID(value) } != unsafe { CFStringGetTypeID() } {
        return None;
    }
    let value = value.cast();
    let length = unsafe { CFStringGetLength(value) };
    let capacity = unsafe { CFStringGetMaximumSizeForEncoding(length, CF_STRING_ENCODING_UTF8) }
        .saturating_add(1);
    let mut bytes = vec![0_u8; capacity as usize];
    if !unsafe {
        CFStringGetCString(
            value,
            bytes.as_mut_ptr().cast(),
            capacity,
            CF_STRING_ENCODING_UTF8,
        )
    } {
        return None;
    }
    let length = bytes
        .iter()
        .position(|byte| *byte == 0)
        .unwrap_or(bytes.len());
    bytes.truncate(length);
    String::from_utf8(bytes).ok()
}
