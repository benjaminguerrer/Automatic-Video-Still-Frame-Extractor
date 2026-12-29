# Automatic Video Still Frame Extractor

Disclaimer: AI was extensively used in the making of these simple scripts, since I am not a coder.

A simple script that looks recursively through a selected folder, looks for video files, and extracts a desired amount of stills evenly distributed across them. There's also another useful script inside the extracted\_frames folder, that immediately flattens all the exported still folders into one, allowing for an easier global visualization of the stills on the same place.

I made this script because I wanted to know which video files in my media library had subtitles burnt in so I could appropiately tag them, since the simplest way to know if you have subtitles burned in, is to watch the video file. Figured if there was a way to extract various frames evenly distributed along the duration of the video, then there would be a high chance of catching a frame with burnt subs, which was my goal.

Windows only.

## Usage

Just download the whole codebase, extract it, download ffmpeg and ffprobe (https://ffbinaries.com/downloads) and place them inside the extracted codebase folder, and then execute the run.bat file. If you wish to flatten the folders of the output, then you can go to the extracted_frames folder and execute the script FlattenFolders.bat. The main run.bat rebuilds the script calling batrebuildtool.ps1, which is pretty usefull in case you accidentally delete the file while clearing out the output directory (...happened plenty of times to me).