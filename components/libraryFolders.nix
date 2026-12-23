#
# Library folders under the media path, one per kind of media. Shared by the *arrs (their root
# folders) and Jellyfin (its libraries), which both create them.
#
mediaPath: {
  tv = "${mediaPath}/tv";
  movies = "${mediaPath}/movies";
  music = "${mediaPath}/music";
}
