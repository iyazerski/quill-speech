use std::process::Command;

fn xcrun(args: &[&str]) -> String {
    let output = Command::new("xcrun").args(args).output().unwrap();
    assert!(output.status.success());
    String::from_utf8(output.stdout).unwrap().trim().to_string()
}

fn main() {
    if cfg!(target_os = "windows") {
        // ONNX Runtime's static MSVC build uses the Windows platform APIs.
        for lib in [
            "advapi32", "bcrypt", "ole32", "shell32", "userenv", "ws2_32", "dxcore",
        ] {
            println!("cargo:rustc-link-lib={lib}");
        }
    }
    if !cfg!(target_os = "macos") {
        return;
    }
    for path in [
        "Package.swift",
        "Sources",
        "scripts/bootstrap.sh",
        "patches",
    ] {
        println!("cargo:rerun-if-changed={path}");
    }
    assert!(
        Command::new("./scripts/bootstrap.sh")
            .status()
            .unwrap()
            .success()
    );
    assert!(
        Command::new("swift")
            .args(["build", "-c", "release", "--product", "StenCoreML"])
            .status()
            .unwrap()
            .success()
    );
    let swift = xcrun(&["--find", "swiftc"]);
    let toolchain = std::path::Path::new(&swift)
        .parent()
        .unwrap()
        .parent()
        .unwrap();
    let sdk = xcrun(&["--show-sdk-path"]);
    println!(
        "cargo:rustc-link-search=native={}/lib/swift/macosx",
        toolchain.display()
    );
    println!("cargo:rustc-link-search=native={sdk}/usr/lib/swift");
    println!("cargo:rustc-link-search=native=.build/release");
    println!("cargo:rustc-link-lib=static=StenCoreML");
    println!("cargo:rustc-link-lib=c++");
}
