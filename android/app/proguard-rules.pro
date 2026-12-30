# Release only. Flutter's Gradle plugin adds this file to the release build,
# after proguard-android-optimize.txt. Debug builds are not shrunk.
#
# flutter_file_dialog writes the names and document paths of the student's
# backup files to logcat:
# - at debug level, in its ordinary messages;
# - in the exception it passes to Log.e when a save or a copy fails.
# R8 cannot drop calls by caller, so this also drops those calls app-wide.
# (-maximumremovedandroidloglevel can name a class, but R8 9.1 keeps Log.e.)
# Warnings and the two-argument Log.e stay.
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int e(java.lang.String, java.lang.String, java.lang.Throwable);
}
