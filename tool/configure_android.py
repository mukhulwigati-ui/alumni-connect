"""Apply the app's Android settings after Flutter generates its platform scaffold."""

from os import environ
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
    # Use the uploaded branding directly, without resampling or extra dependencies.
    logo = Path("assets/images/fam_logo.png")
    if logo.read_bytes()[:8] != bytes.fromhex("89504e470d0a1a0a"):
        raise ValueError("FAM launcher logo must be a PNG")
    drawable = Path("android/app/src/main/res/drawable-nodpi")
    drawable.mkdir(parents=True, exist_ok=True)
    copyfile(logo, drawable / "fam_launcher.png")
    app.set(ANDROID + "icon", "@drawable/fam_launcher")
    app.set(ANDROID + "roundIcon", "@drawable/fam_launcher")
    channel = "com.google.firebase.messaging.default_notification_channel_id"
    target = next((node for node in app.findall("meta-data") if node.get(NAME) == channel), None)
    if target is None:
        target = xml.SubElement(app, "meta-data", {NAME: channel})
    target.set(VALUE, "fam_activity")
    xml.indent(document, space="    ")
    document.write(manifest, encoding="unicode")

    # FirebaseInitProvider reads these public Android client settings when the
    # process starts in the background, before any Flutter code is running.
    firebase = xml.Element("resources")
    for resource, variable, default in (
        ("google_app_id", "FIREBASE_APP_ID", "1:762258501062:android:04b21e8786a9bfe220d6c7"),
        ("google_api_key", "FIREBASE_API_KEY", "AIzaSyCWQb7umyCHk624d_uaDlIuAyudAR-IZ7s"),
        ("gcm_defaultSenderId", "FIREBASE_SENDER_ID", "762258501062"),
        ("project_id", "FIREBASE_PROJECT_ID", "alumni-connect-df5bf"),
    ):
        xml.SubElement(firebase, "string", {"name": resource, "translatable": "false"}).text = environ.get(variable, default)
    firebase_document = xml.ElementTree(firebase)
    xml.indent(firebase_document, space="    ")
    firebase_document.write(Path("android/app/src/main/res/values/fam_firebase.xml"), encoding="unicode")

    activity = Path("android/app/src/main/kotlin/id/alumniconnect/alumni_connect/MainActivity.kt")
    copyfile(Path(__file__).parent / "android" / "MainActivity.kt", activity)


if __name__ == "__main__":
    configure()
