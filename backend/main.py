import logging
import re
import shutil
import tempfile
from pathlib import Path
from urllib.parse import urlsplit

from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse
from pydantic import BaseModel
from starlette.background import BackgroundTask
from yt_dlp import YoutubeDL
from yt_dlp.utils import DownloadError

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = FastAPI(title="Shorts Saver API", version="1.0.0")
_SHORTS_PATH = re.compile(r"^/shorts/([A-Za-z0-9_-]{6,20})/?$")
_ALLOWED_HOSTS = {"youtube.com", "www.youtube.com", "m.youtube.com"}


class DownloadRequest(BaseModel):
    url: str


def validate_shorts_url(value: str) -> str:
    try:
        parsed = urlsplit(value.strip())
        host = (parsed.hostname or "").lower()
        match = _SHORTS_PATH.fullmatch(parsed.path)
        if (
            parsed.scheme.lower() not in {"http", "https"}
            or host not in _ALLOWED_HOSTS
            or parsed.port is not None
            or parsed.username is not None
            or parsed.password is not None
            or match is None
        ):
            raise ValueError
    except (ValueError, UnicodeError):
        raise HTTPException(
            status_code=422,
            detail="Enter a valid YouTube Shorts link.",
        ) from None
    return f"https://www.youtube.com/shorts/{match.group(1)}"


def _failure_status(error: DownloadError) -> tuple[int, str]:
    message = str(error).lower()
    unavailable_terms = ("private video", "video unavailable", "has been removed", "not available")
    if any(term in message for term in unavailable_terms):
        return 404, "This Short is unavailable or private."
    return 502, "The video could not be downloaded. It may be unavailable or the network failed."


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.post("/download")
def download(request: DownloadRequest) -> FileResponse:
    video_url = validate_shorts_url(request.url)
    work_dir = Path(tempfile.mkdtemp(prefix="shorts-download-"))
    options = {
        "format": "bestvideo[height<=1080]+bestaudio/best[height<=1080]",
        "merge_output_format": "mp4",
        "recodevideo": "mp4",
        "outtmpl": str(work_dir / "%(id)s.%(ext)s"),
        "noplaylist": True,
        "quiet": True,
        "no_warnings": True,
        "restrictfilenames": True,
    }
    response_owns_work_dir = False
    try:
        with YoutubeDL(options) as ydl:
            info = ydl.extract_info(video_url, download=True)
        video_files = list(work_dir.glob("*.mp4"))
        if not video_files:
            raise DownloadError("yt-dlp did not produce an MP4 file")
        video_path = video_files[0]
        video_id = re.sub(r"[^A-Za-z0-9_-]", "", str(info.get("id", "short")))
        response = FileResponse(
            video_path,
            media_type="video/mp4",
            filename=f"{video_id or 'short'}.mp4",
            background=BackgroundTask(shutil.rmtree, work_dir, ignore_errors=True),
        )
        response_owns_work_dir = True
        return response
    except DownloadError as error:
        status, detail = _failure_status(error)
        logger.warning("Short download failed: %s", detail)
        raise HTTPException(status_code=status, detail=detail) from None
    finally:
        if not response_owns_work_dir:
            shutil.rmtree(work_dir, ignore_errors=True)
