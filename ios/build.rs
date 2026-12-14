/// Имя, которое Яндекс показывает в списке устройств аккаунта.
const APP_NAME: &str = "Яндекс Музыка RS";

fn main() {
    println!("cargo:rustc-env=APP_NAME={APP_NAME}");
    println!("cargo:rerun-if-changed=../android/ui");
    slint_build::compile("../android/ui/app.slint").unwrap();
}
