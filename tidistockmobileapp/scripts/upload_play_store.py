#!/usr/bin/env python3
"""Upload and publish a signed TIDI Wealth Android .aab via Google Play Developer API v3.

Uses the authorized Play Publisher service account key (default:
/home/pk/Alphaquark_docs/AlphaQuark/keys/ALPHAQUARK/ANDROID/play-publisher.json
or PLAY_PUBLISHER_JSON env var). Never prints key contents.

Examples:
  python3 scripts/upload_play_store.py --list-tracks
  python3 scripts/upload_play_store.py \
      --aab build/app/outputs/bundle/release/Tidi-Wealth-3.0.67-171-release.aab \
      --track production \
      --release-name "3.0.67 (171)" \
      --notes "Live Fundamental Scans, Stock Charts & XBRL Fundamentals, Watchlist & Alerts, Daily Poll, Ask Manoj Q&A."
"""

from __future__ import annotations

import argparse
import os
import sys

from google.oauth2 import service_account
from googleapiclient.discovery import build
from googleapiclient.http import MediaFileUpload

DEFAULT_PACKAGE = "com.tidi.tidistockmobileapp"
DEFAULT_KEY_PATH = (
    "/home/pk/Alphaquark_docs/AlphaQuark/keys/ALPHAQUARK/ANDROID/play-publisher.json"
)
SCOPES = ["https://www.googleapis.com/auth/androidpublisher"]


def build_service(key_path: str):
    if not os.path.isfile(key_path):
        raise FileNotFoundError(
            f"Play publisher service account JSON not found at: {key_path}"
        )
    creds = service_account.Credentials.from_service_account_file(
        key_path, scopes=SCOPES
    )
    return build("androidpublisher", "v3", credentials=creds, cache_discovery=False)


def list_tracks(svc, package: str) -> None:
    edit = svc.edits().insert(packageName=package, body={}).execute()
    edit_id = edit["id"]
    try:
        res = svc.edits().tracks().list(packageName=package, editId=edit_id).execute()
        for t in res.get("tracks", []):
            releases = [
                {
                    "name": r.get("name"),
                    "status": r.get("status"),
                    "versionCodes": r.get("versionCodes"),
                }
                for r in t.get("releases", [])
            ]
            print(f"track={t.get('track')}: {releases}")
    finally:
        svc.edits().delete(packageName=package, editId=edit_id).execute()


def upload_aab(
    svc,
    *,
    package: str,
    aab_path: str,
    track: str,
    status: str,
    release_name: str | None,
    notes: str | None,
    language: str,
    changes_not_sent_for_review: bool,
    dry_run: bool,
) -> None:
    if not os.path.isfile(aab_path):
        raise FileNotFoundError(f"AAB file not found: {aab_path}")

    size_mb = os.path.getsize(aab_path) / (1024 * 1024)
    print(f"Package: {package}")
    print(f"Track:   {track} (status={status})")
    print(f"AAB:     {aab_path} ({size_mb:.2f} MB)")

    edit = svc.edits().insert(packageName=package, body={}).execute()
    edit_id = edit["id"]
    print(f"Created Play edit: {edit_id}")

    try:
        media = MediaFileUpload(
            aab_path,
            mimetype="application/octet-stream",
            resumable=True,
            chunksize=10 * 1024 * 1024,
        )
        req = svc.edits().bundles().upload(
            packageName=package, editId=edit_id, media_body=media
        )
        bundle = None
        while bundle is None:
            progress, bundle = req.next_chunk()
            if progress:
                print(f"Upload progress: {int(progress.progress() * 100)}%", flush=True)

        version_code = bundle["versionCode"]
        print(
            f"Uploaded bundle: versionCode={version_code}, sha256={bundle.get('sha256')}"
        )

        release_obj: dict = {
            "versionCodes": [str(version_code)],
            "status": status,
        }
        if release_name:
            release_obj["name"] = release_name
        if notes:
            release_obj["releaseNotes"] = [{"language": language, "text": notes}]

        track_body = {"track": track, "releases": [release_obj]}
        updated = (
            svc.edits()
            .tracks()
            .update(
                packageName=package,
                editId=edit_id,
                track=track,
                body=track_body,
            )
            .execute()
        )
        print(f"Assigned to track '{track}': {updated.get('releases')}")

        if dry_run:
            svc.edits().validate(packageName=package, editId=edit_id).execute()
            print("Dry-run validate succeeded; deleting edit without committing.")
            svc.edits().delete(packageName=package, editId=edit_id).execute()
            return

        committed = (
            svc.edits()
            .commit(
                packageName=package,
                editId=edit_id,
                changesNotSentForReview=changes_not_sent_for_review,
            )
            .execute()
        )
        print(f"COMMITTED Play edit: {committed}")
    except Exception:
        try:
            svc.edits().delete(packageName=package, editId=edit_id).execute()
        except Exception:
            pass
        raise


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Upload & publish TIDI Wealth Android .aab via Play Developer API v3"
    )
    parser.add_argument(
        "--key",
        default=os.environ.get("PLAY_PUBLISHER_JSON", DEFAULT_KEY_PATH),
        help="Path to authorized Play Publisher service account JSON",
    )
    parser.add_argument("--package", default=DEFAULT_PACKAGE)
    parser.add_argument("--list-tracks", action="store_true")
    parser.add_argument("--aab", help="Path to signed release .aab")
    parser.add_argument(
        "--track",
        default="production",
        choices=["internal", "alpha", "beta", "production"],
    )
    parser.add_argument(
        "--status",
        default="completed",
        choices=["completed", "draft", "inProgress", "halted"],
    )
    parser.add_argument("--release-name", help="Release display name (e.g. '3.0.67 (171)')")
    parser.add_argument("--notes", help="What's new release notes text")
    parser.add_argument("--language", default="en-US")
    parser.add_argument("--changes-not-sent-for-review", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    svc = build_service(args.key)
    if args.list_tracks:
        list_tracks(svc, args.package)
        return 0
    if not args.aab:
        parser.error("--aab is required unless --list-tracks is set")
    upload_aab(
        svc,
        package=args.package,
        aab_path=args.aab,
        track=args.track,
        status=args.status,
        release_name=args.release_name,
        notes=args.notes,
        language=args.language,
        changes_not_sent_for_review=args.changes_not_sent_for_review,
        dry_run=args.dry_run,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
