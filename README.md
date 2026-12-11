# Audiobook Player

An offline SwiftUI audiobook player for iPhone, with an iOS 17 deployment target. Import unprotected M4B or MP3 audio from Files. The app keeps local copies and saves your listening position per book.

Open `AudiobookPlayer.xcodeproj` in Xcode 27.2 and select the shared **AudiobookPlayer** scheme. Choose an iPhone simulator to build, or choose your connected iPhone and set your team under **Signing & Capabilities** to install on it.

In the library, open **Import audiobook** and choose **Single Audiobook** for one M4B or MP3. Choose **MP3 Chapters** to group two or more MP3s. Review their order and enter a book title before importing.

See the [verification guide](docs/verification.md) for exact commands and the iPhone acceptance checks.
