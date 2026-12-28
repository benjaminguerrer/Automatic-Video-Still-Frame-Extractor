# Automatic Video Still Frame Extractor

Disclaimer: AI was extensively used in the making of these simple scripts, since I am not a coder.

A simple script that looks recursively through a selected folder, looks for video files, and extracts a desired amount of stills evenly distributed across them. There's also another useful script inside the extracted\_frames folder, that immediately flattens all the exported still folders into one, allowing for an easier global visualization of the stills on the same place.

I made this script because I wanted to know which video files in my media library had subtitles burnt in so I could appropiately tag them, since the simplest way to know if you have subtitles burned in, is to watch the video file.

Windows only.

## Usage

Just download the whole codebase, extract it, download ffmpeg and ffprobe (https://ffbinaries.com/downloads) and place them inside the extracted codebase folder, and then execute the run.bat file. If you wish to flatten the folders of the output, then you can go to the extracted_frames folder and execute the script FlattenFolders.bat. There's a backup of the script on the main folder, you just need to copy and paste it inside the extracted_frames folder, remove the .bak termination from it's name, and you're good to go.