"""Apply the app's Android settings after Flutter generates its platform scaffold."""

from pathlib import Path
from shutil import copyfile

ANDROID = "{http://schemas.android.com/apk/res/android}"
NAME = ANDROID + "name"
VALUE = ANDROID + "value"

def configure() -> None:
    import xml.etree.ElementTree as xml

    xml.register_namespace("android", ANDROID[1:-1])
    manifest = Path("android/app/src/main/AndroidManifest.xml")
    document = xml.parse(manifest)
    root = document.getroot()
    for permission in ("android.permission.INTERNET", "android.permission.POST_NOTIFICATIONS"):
        if not any(node.get(NAME) == permission for node in root.findall("uses-permission")):
            root.insert(0, xml.Element("uses-permission", {NAME: permission}))

    app = root.find("application")
    if app is None:
        raise ValueError("Generated Android manifest does not have an application")
    app.set(ANDROID + "label", "ALUMNI CONNECT")
    channel = "com.google.firebase.messaging.default_notification_channel_id"
    target = next((node for node in app.findall("meta-data") if node.get(NAME) == channel), None)
    if target is None:
        target = xml.SubElement(app, "meta-data", {NAME: channel})
    target.set(VALUE, "fam_activity")
    xml.indent(document, space="    ")
    document.write(manifest, encoding="unicode")

    activity = Path("android/app/src/main/kotlin/id/alumniconnect/alumni_connect/MainActivity.kt")
    copyfile(Path(__file__).parent / "android" / "MainActivity.kt", activity)


if __name__ == "__main__":
    configure()
