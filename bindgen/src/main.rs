//! The tool that writes the Swift side of the bridge. `build.sh` runs it on
//! the compiled bridge; what it writes is not kept in the repo.

fn main() {
    uniffi::uniffi_bindgen_swift();
}
