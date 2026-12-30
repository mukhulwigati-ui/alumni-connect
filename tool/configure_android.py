"""Apply the app's Android settings after Flutter generates its platform scaffold."""

from os import environ
from pathlib import Path
from shutil import copyfile

ANDROID = "{http://schemas.android.com/apk/res/android}"
NAME = ANDROID + "name"
VALUE = ANDROID + "value"

def configure_play_update() -> None:
    gradle = Path("android/app/build.gradle.kts")
    source = gradle.read_text()
    dependency = 'implementation("com.google.android.play:app-update:2.1.0")'
    if dependency in source:
        return
    if "com.google.android.play:app-update:" in source:
        raise ValueError("Unexpected Play in-app update library version")
    gradle.write_text(source + "\n\ndependencies {\n    " + dependency + "\n}\n")


def configure_signing() -> None:
    if environ.get("FAM_ANDROID_SIGNED_RELEASE") != "true":
        return
    variables = ("FAM_SIGN_STORE", "FAM_SIGN_STORE_PASSWORD", "FAM_SIGN_ALIAS", "FAM_SIGN_KEY_PASSWORD")
    if not all(environ.get(name) for name in variables) or not Path(environ["FAM_SIGN_STORE"]).is_file():
        raise ValueError("Release signing credentials are incomplete")
    gradle = Path("android/app/build.gradle.kts")
    source = gradle.read_text()
    scaffold = 'signingConfig = signingConfigs.getByName("debug")'
    if source.count(scaffold) != 1 or source.count("    buildTypes {") != 1:
        raise ValueError("Unexpected Gradle signing scaffold")
    release_config = """
    signingConfigs {
        create("famRelease") {
            storeFile = file(System.getenv("FAM_SIGN_STORE"))
            storePassword = System.getenv("FAM_SIGN_STORE_PASSWORD")
            keyAlias = System.getenv("FAM_SIGN_ALIAS")
            keyPassword = System.getenv("FAM_SIGN_KEY_PASSWORD")
        }
    }

"""
    gradle.write_text(source.replace("    buildTypes {", release_config + "    buildTypes {").replace(
        scaffold, 'signingConfig = signingConfigs.getByName("famRelease")'))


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
    app.set(ANDROID + "label", "FAM FAALUJA")
    activity_node = next(node for node in app.findall("activity") if node.get(NAME, "").endswith("MainActivity"))
    if not any(node.get(NAME) == "flutter_deeplinking_enabled" for node in activity_node.findall("meta-data")):
        xml.SubElement(activity_node, "meta-data", {NAME: "flutter_deeplinking_enabled", VALUE: "false"})
    if not any(node.get(ANDROID + "autoVerify") == "true" for node in activity_node.findall("intent-filter")):
        link_filter = xml.SubElement(activity_node, "intent-filter", {ANDROID + "autoVerify": "true"})
        xml.SubElement(link_filter, "action", {NAME: "android.intent.action.VIEW"})
        for category in ("android.intent.category.DEFAULT", "android.intent.category.BROWSABLE"):
            xml.SubElement(link_filter, "category", {NAME: category})
        xml.SubElement(link_filter, "data", {ANDROID + "scheme": "https", ANDROID + "host": "famedia.web.id", ANDROID + "pathPrefix": "/post/"})
        xml.SubElement(link_filter, "data", {ANDROID + "scheme": "https", ANDROID + "host": "fam-media-api.mukhulwigati.workers.dev", ANDROID + "pathPrefix": "/post/"})
        status_filter = xml.SubElement(activity_node, "intent-filter", {ANDROID + "autoVerify": "true"})
        xml.SubElement(status_filter, "action", {NAME: "android.intent.action.VIEW"})
        for category in ("android.intent.category.DEFAULT", "android.intent.category.BROWSABLE"):
            xml.SubElement(status_filter, "category", {NAME: category})
        for host in ("famedia.web.id", "fam-media-api.mukhulwigati.workers.dev"):
            xml.SubElement(status_filter, "data", {ANDROID + "scheme": "https", ANDROID + "host": host, ANDROID + "pathPattern": "/.*/status/.*"})
    # Auth/open-app routes are exact official-domain paths. Do not claim the
    # homepage or worker host, and do not combine paths with other hosts.
    for path in ("/aktivasi/", "/aktivasi", "/buka-aplikasi/", "/buka-aplikasi"):
        if any(data.get(ANDROID + "scheme") == "https" and
               data.get(ANDROID + "host") == "famedia.web.id" and
               data.get(ANDROID + "path") == path
               for node in activity_node.findall("intent-filter") for data in node.findall("data")):
            continue
        auth_filter = xml.SubElement(activity_node, "intent-filter", {ANDROID + "autoVerify": "true"})
        xml.SubElement(auth_filter, "action", {NAME: "android.intent.action.VIEW"})
        for category in ("android.intent.category.DEFAULT", "android.intent.category.BROWSABLE"):
            xml.SubElement(auth_filter, "category", {NAME: category})
        xml.SubElement(auth_filter, "data", {ANDROID + "scheme": "https", ANDROID + "host": "famedia.web.id", ANDROID + "path": path})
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
    configure_play_update()
    configure_signing()
