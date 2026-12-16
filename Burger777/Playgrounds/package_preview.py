"""Make the standalone iPad App Playground from the current Xcode sources."""
from pathlib import Path
from textwrap import indent
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

HERE = Path(__file__).resolve().parent
APP = HERE.parent / "App"
CORE = HERE.parent / "Core"
PACKAGE = "Burger777.swiftpm/"


def collect_files():
    # The preview has a separate PIN service and embeds the same menu script
    # as a Swift constant because the runner can relocate resource bundles.
    files = {}
    for source in sorted([*APP.glob("*.swift"), *CORE.glob("*.swift")]):
        if source.name != "DeviceServices.swift":
            files[source.name] = source.read_bytes()
    files["Package.swift"] = (HERE / "Package.swift.in").read_bytes()
    files["PINVault.swift"] = (HERE / "PINVault.swift").read_bytes()
    files["PrivacyInfo.xcprivacy"] = (APP / "PrivacyInfo.xcprivacy").read_bytes()
    for resource in sorted((APP / "Assets.xcassets").rglob("*")):
        if resource.is_file() and not resource.name.startswith(".") and not resource.is_symlink():
            files[resource.relative_to(APP).as_posix()] = resource.read_bytes()

    script = (APP / "Burger777Page.js").read_text(encoding="utf-8")
    if '"""#' in script or '\\#(' in script:
        raise ValueError("The menu script needs a different Swift raw string delimiter")
    source = ('enum PageProtections {\n    static let source: String? = #"""\n'
              + indent(script.rstrip("\n"), "    ") + '\n    """#\n}\n')
    files["PageProtections.swift"] = source.encode()
    return {PACKAGE + name: data for name, data in files.items()}


def build():
    output = HERE.parent / "build" / "Burger777-Playgrounds.zip"
    output.parent.mkdir(exist_ok=True)
    entries = collect_files()
    entries["Start-Here-AR.txt"] = (HERE / "Start-Here-AR.txt").read_bytes()
    # Explicit directory entries keep the document package intact in Files.
    dirs = {p.as_posix() + "/" for name in entries for p in Path(name).parents if p != Path(".")}
    with ZipFile(output, "w") as archive:
        for name in sorted(dirs.union(entries)):
            info = ZipInfo(name)
            info.create_system = 3
            info.external_attr = (0o40755 << 16 | 16) if name in dirs else (0o100644 << 16)
            archive.writestr(info, entries.get(name, b""), compress_type=ZIP_DEFLATED, compresslevel=9)
    print(output)


if __name__ == "__main__":
    build()
