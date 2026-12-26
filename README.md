# Shorts Saver

Flutter Android app with a FastAPI/yt-dlp backend. The backend downloads an MP4
with a maximum video height of 1080p and merges audio/video with server-side
FFmpeg. On Android 10+, the app saves through MediaStore to
`Downloads/VideoWallpaper`; Android 9 and earlier use the same public folder
with the legacy storage permission. The saved file is scanned for gallery apps.

## Run the backend

The backend requires Python 3.12, FFmpeg, and Node.js on the server (yt-dlp
uses the JavaScript runtime when extracting YouTube formats):

```sh
cd backend
python -m venv .venv
. .venv/bin/activate
pip install -r requirements.txt
uvicorn main:app --host 0.0.0.0 --port 8000
```

Or build and run the Docker image, which installs FFmpeg:

```sh
docker build -t shorts-saver-api backend
docker run --rm -p 8000:8000 shorts-saver-api
```

Deploy the API behind HTTPS before using it outside a trusted development
network. The app expects `POST /download` with `{"url":"https://youtube.com/shorts/..."}`.
The response is an MP4 file (`video/mp4`); invalid links return 422 and unavailable
videos return 404.

## Build the Android app

Install Flutter (3.29 or newer) and Android SDK, then set the backend URL when
building. Use a publicly reachable HTTPS URL for a deployed backend. For a local
emulator, expose the local backend through a secure development tunnel.

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define=API_BASE_URL=https://your-api.example
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

## Backend tests

```sh
cd backend
python -m pip install -r requirements.txt
python -m unittest
```

Only public Shorts links hosted on YouTube are accepted. Use this app only for
videos you are authorized to download and in compliance with applicable terms
and copyright law.
