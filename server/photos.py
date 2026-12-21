from calendar import monthrange
from hashlib import sha256
from io import BytesIO

from family import local
from fastapi.responses import Response
from PIL import Image, ImageOps, UnidentifiedImageError
from store import DAY, Problem, check, iso, uid

LIMIT = 20 * 1024 * 1024


def validate(raw, checksum):
    check(sha256(raw).hexdigest() == checksum, "CHECKSUM_MISMATCH", 422)
    try:
        with Image.open(BytesIO(raw), formats=["JPEG", "PNG", "WEBP"]) as im:
            check(im.width * im.height <= 40000000, "BODY_TOO_LARGE", 413)
            check(not getattr(im, "is_animated", False), "UNSUPPORTED_IMAGE", 415)
            im.load()
            return Image.MIME[im.format]
    except (
        OSError,
        UnidentifiedImageError,
        Image.DecompressionBombError,
        ValueError,
        SyntaxError,
    ):
        raise Problem(415, "UNSUPPORTED_IMAGE")


def attach(tx, key):
    f = tx.get("file", key)
    check(f["account_id"] == tx.me["account_id"], "FORBIDDEN", 403)
    check(
        f["storage_state"] == "staged" and f["created_at"] + DAY > tx.t,
        "FILE_UNAVAILABLE",
        410,
    )
    tx.update("file", f, storage_state="ready")


def readable(tx, key):
    f = tx.get("file", key)
    check(f["storage_state"] != "removed", "FILE_EXPIRED", 410)
    if f["storage_state"] == "staged":
        check(f["account_id"] == tx.me["account_id"], "NOT_FOUND", 404)
        check(f["created_at"] + DAY > tx.t, "FILE_EXPIRED", 410)
    else:
        photo = tx.first("select * from photo where file_id=?", key)
        if photo:
            check(
                not photo["expired_at"] and photo["expires_at"] > tx.t,
                "FILE_EXPIRED",
                410,
            )
        else:
            check(
                tx.first(
                    "select 1 from revision where file_id=? union select 1 from member where file_id=?",
                    key,
                    key,
                ),
                "NOT_FOUND",
                404,
            )
    return f


def meta(f):
    return dict(
        file_id=f["id"],
        checksum=f["checksum"],
        size_bytes=f["size_bytes"],
        storage_state=f["storage_state"],
    )


def routes(route):
    @route("POST", "files")
    def upload(tx, b, p):
        file_id = uid()
        relative = "files/" + file_id
        with (tx.root / relative).open("xb") as out:
            out.write(tx.raw)
        tx.add(
            "file",
            id=file_id,
            account_id=tx.me["account_id"],
            checksum=b["checksum"],
            size_bytes=len(tx.raw),
            mime_type=b["mime"],
            relative_path=relative,
        )
        return meta(tx.get("file", file_id))

    @route("GET", "files/{id}")
    def info(tx, b, p):
        return meta(readable(tx, p["id"]))

    @route("GET", "files/{id}/content")
    def read(tx, b, p):
        f = readable(tx, p["id"])
        path = tx.root / "files" / f["id"]
        variant = tx.params.get("variant", "preview")
        check(variant in ("original", "preview", "thumbnail"))
        if variant == "original":
            return Response(path.read_bytes(), media_type=f["mime_type"])
        with Image.open(path) as im:
            size = 320 if variant == "thumbnail" else 1600
            out = BytesIO()
            im.thumbnail((size, size))
            clean = ImageOps.exif_transpose(im).convert("RGB")
            clean.info.clear()
            clean.save(out, format="JPEG", quality=85)
            return Response(out.getvalue(), media_type="image/jpeg")

    @route("POST", "meals/{id}/photos")
    def photo(tx, b, p):
        tx.get("meal", p["id"])
        if b.get("item_id"):
            check(tx.get("item", b["item_id"])["meal_id"] == p["id"])
        attach(tx, b["file_id"])
        months = tx.get("settings", "system")["purchase_photo_months"]
        dt = local(tx)
        y, m = divmod(dt.year * 12 + dt.month - 1 + months, 12)
        expiry = int(
            dt.replace(
                year=y, month=m + 1, day=min(dt.day, monthrange(y, m + 1)[1])
            ).timestamp()
            * 1000
        )
        key = tx.add(
            "photo", meal_id=p["id"], uploader_id=tx.mid, expires_at=expiry, **b
        )
        return dict(
            id=key, meal_id=p["id"], uploader_id=tx.mid, expires_at=iso(expiry), **b
        )

    @route("GET", "meals/{id}/photos")
    def photos(tx, b, p):
        return [
            dict(
                id=r["id"],
                file_id=r["file_id"],
                uploader_id=r["uploader_id"],
                expires_at=iso(r["expires_at"]),
            )
            for r in tx.query(
                "select * from photo where meal_id=? and expired_at is null and expires_at>?",
                p["id"],
                tx.t,
            )
        ]
