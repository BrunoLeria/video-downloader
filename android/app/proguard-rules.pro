# youtubedl-android reads yt-dlp's JSON with Jackson reflection.
-keep class com.yausername.** { *; }
-keep class com.fasterxml.jackson.** { *; }
-dontwarn com.fasterxml.jackson.databind.**
-dontwarn java.beans.**
# youtubedl-android unzips Python and ffmpeg with Commons Compress, which
# registers its zip extra-field classes by reflection; R8 must not merge them.
-keep class org.apache.commons.compress.** { *; }
-dontwarn org.apache.commons.compress.**
