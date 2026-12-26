# mpv-youtube-extended

Browse YouTube from inside mpv. Search, your feeds and related videos are shown as a thumbnail grid you can navigate with the keyboard or mouse, with a right-click menu, downloads, channel and playlist views, and a comments overlay.

This is an extended fork of [Lunedor/mpv-youtube-search](https://github.com/Lunedor/mpv-youtube-search). The original provides the search grid with thumbnails; this version adds uosc integration, mouse support, feeds, comments etc.

## Preview

https://github.com/user-attachments/assets/ca25a711-52b3-486b-bd9d-7584887fe877



## Features

- **Search** YouTube from a uosc popup and see results as a 4 x 2 thumbnail grid with title, channel, duration and views
- **Mouse support**: hover to select, click to play, double-click to append, right-click for a menu, clickable page buttons
- **Right-click menu** (uosc): play, append, copy link, download, and open channels or playlists
- **Comments overlay** for the playing video, sorted by top or newest
- **Feeds** (need a browser login): Home, Subscriptions, Watch history, Watch Later, Liked videos, and your own extra playlist
- **Related videos** for the playing video: All, Related tab, From your search, From channel, Recently uploaded, For you
- **Channels and playlists**: open a channel (Latest / Most popular) or a playlist / mix as its own grid; pasting a playlist URL into mpv can show it as a grid too
- **Downloads** through yt-dlp: same quality as the playing video, pick a quality, default quality, audio only, subtitles only, video with embedded subtitles, a time section, or a whole playlist
- **Saved lists** so reopening a feed or search is instant (Ctrl+R refreshes), with a configurable lifetime per feed type
- **Customisable colours**, keys, counts per feed and download behaviour


### New(er) features

- Remember previous windows/grids
- Include comment replies, live chats, live chat replays, autoload
- Better cookie handling from browser/cookies.txt
- Resolve youtube links to titles in the playlist as they are added


## (New) Important to know
- Previously  `youtube_api_key` would only be used to get `view_count` info for a very small number of videos that missed it. but now it's kind of necessary if you use the youtube links to titles in mpv playlist function. Otherwise it will use yt-dlp to get the titles which puts your IP into a bigger chance of being flagged/rate limited depending on your use case. It's also necessary for a couple of feed options which fail to get channel names and other info by default.
- Comments have replies now and they can be autoloaded. However you'd want to keep the fetch numbers minimum so they take a shorter duration to load.
- Cookies handling is a bit more pronounced now. First it will try the preferred way (browser/cookies.txt) and fallback to the other option automatically if personalized results fail to load. For cookies.txt it's preferred to get it from logging into a private browser instance and closing the window right after getting the cookie file using extensions. For getting live cookies from browser firefox is preferred since chromium has a stricter encryption, faster rotation(?) etc. Theoretically using youtube in the same instance of browser where live cookie is being collected should be fine but better results were found if the browser path was indicated to a profile that isn's actively being used.
- Try to lessen the numbers of ytdlp calls and such so there's less chances for IP being flagged or rate limited. Comments, live chats, related videos etc features keep using yt-dlp (and Curl) for new fetches everytime so tune the cache timings and previous window management to your personal use case to avoid such limitations.


## Requirements

- [mpv](https://mpv.io/) 0.38 or newer (the script uses `mp.input`)
- [yt-dlp](https://github.com/yt-dlp/yt-dlp) and [ffmpeg](https://ffmpeg.org/), on your `PATH` or set with `yt_dlp_path` / `ffmpeg_path`
- [uosc](https://github.com/tomasklaen/uosc) (optional but preferred). The right-click menu, search popup and the download, channel and related menus need it. Without uosc, set `use_uosc = no`
- A browser you are logged in to YouTube with, for the feeds and related videos. Search and playback work without logging in
- `youtube_api_key` to a free YouTube Data API v3 key. Go to [Google Cloud console](https://console.cloud.google.com) to configure from `APIs and Services` option.
- `cookies.txt` extracted from a private browser instance (logged in) for better fallback handling.

## Installation

1. Copy `mpv-youtube-search-extended.lua` into mpv's `scripts` folder (for portable mpv: `portable_config/scripts`).
2. Restart mpv.
3. Press `Ctrl+Alt+s` to search, or `Ctrl+y` for the feeds menu.

The script creates these in your mpv config folder:

| Path | Purpose |
| --- | --- |
| `ytsearch_bgra/` | converted thumbnails |
| `ytsearch_cache/` | saved lists |
| `ytsearch_cookies.txt` | cookies imported from your browser |
| `ytsearch_cookies.txt.stamp` | to know how long ago cookie file was changed |
| `ytsearch_windows.json` | to remember previous windows in between sessions |

## Configuration


Every option is documented in the `opts` table at the top of the script. To change options without editing the script, create:

```
script-opts/mpv-youtube-search.conf
```

and put only the options you want to change in it, one per line, without quotes around text values. Booleans are `yes` / `no`.

```ini
browser=firefox
browser_profile=
download_dir=~/Videos/YouTube
accent_color=CDBCFC
page_buttons=no
```

The config file is always named `mpv-youtube-search.conf`, whatever the script file is called. On Windows, use forward slashes in paths.
Using script itself to edit and such is preferred since all necessary information is there already at the top as local opts and doesnt really require a script-opt config file.

### Logging in (feeds and related videos)

Set `browser` to the browser you are logged in to YouTube with (`firefox`, `chrome`, `chromium`, `edge`, `brave`, `opera`, `vivaldi`, `safari`...). The script imports its cookies with yt-dlp's `--cookies-from-browser`.

- For Firefox forks or portable browsers, set `browser_profile` to the profile name or its full folder path.
- `cookie_refresh_hours` (default 1) controls how often cookies are re-imported. `0` means on every mpv start.
- To refresh manually, use **Refresh cookies** in the feeds menu (`Ctrl+y`).
- Chromium-based browsers can fail to export cookies while the browser is open. If a refresh fails, close the browser and try again.

### Optional: view counts

Some feeds (Home, Subscriptions...) don't include view counts. Set `youtube_api_key` to a free YouTube Data API v3 key to fill a whole page with one request. Without a key you can set `views_fallback_single = yes` to look videos up one by one (slow).

## Default keys

| Key | Action |
| --- | --- |
| `Ctrl+Alt+s` | Search |
| `Ctrl+y` | Feeds menu |
| `Ctrl+H` | Home |
| `Ctrl+S` | Subscriptions |
| `Ctrl+R` | Watch history |
| `Ctrl+W` | Watch Later |
| `Ctrl+L` | Liked videos |
| `Ctrl+Alt+r` | Related videos (All) |
| `Ctrl+Alt+e` | Related videos (Related tab) |
| `Ctrl+Alt+c` | Comments overlay |

All of these can be changed in the options.

### In the grid

| Key / mouse | Action |
| --- | --- |
| Arrows / mouse move | Select |
| `Enter` / click | Play, or open a channel / playlist |
| `Shift+Enter` / double-click | Append to the playlist |
| `Ctrl+Enter` | Play and queue the rest |
| `N` / `P` | Next / previous page |
| `Ctrl+R` | Refresh (fetch fresh results) |
| `Ctrl+C` | Copy link |
| `Backspace` | Back |
| `Esc` | Close |
| Right-click | Menu |
| `G` | "Go to" menu (when `nav_menu_key = yes`) |

## Extra actions for `input.conf` or `uosc.conf`

Add these to your input.conf for menu options. Use your preferred keys.

```
_           script-binding mpv-youtube-feed-menu                      #! Youtube-extended> Menu
_           script-binding mpv-youtube-search                         #! Youtube-extended> Search
_           script-binding feed-direct-home                           #! Youtube-extended> Feeds > Home
_           script-binding feed-direct-subscriptions                  #! Youtube-extended> Feeds > Subscriptions
_           script-binding feed-direct-history                        #! Youtube-extended> Feeds > Watch History
_           script-binding feed-direct-watch_later                    #! Youtube-extended> Feeds > Watch Later
_           script-binding feed-direct-liked                          #! Youtube-extended> Feeds > Liked Videos
_           script-binding feed-direct-my_playlist                    #! Youtube-extended> Feeds > My Playlist
_           script-binding yt-related                                 #! Youtube-extended> Feeds > Related Videos
_           script-binding yt-comments                                #! Youtube-extended> Comments (Top / New)
_           script-binding yt-open-last                               #! Youtube-extended> Open last window
_           script-binding yt-refresh-cookies                         #! Youtube-extended> Refresh cookies
_           script-binding yt-download-menu                           #! Youtube-extended> Download > Menu
_           script-binding yt-download-current                        #! Youtube-extended> Download > Same quality as playing video
_           script-binding yt-download-choose                         #! Youtube-extended> Download > Choose quality...
_           script-binding yt-download-default                        #! Youtube-extended> Download > Default quality
_           script-binding yt-download-audio                          #! Youtube-extended> Download > Audio only
_           script-binding yt-download-subs                           #! Youtube-extended> Download > Subtitles only
_           script-binding yt-download-embed                          #! Youtube-extended> Download > Video + subtitles
_           script-binding yt-download-section                        #! Youtube-extended> Download > Section (start-end)

```

Additionally you can add buttons in uosc.conf simply by adding `button:yt_comments` , `button:yt_related` etc in the controls= line

Available names: `yt-download-menu`, `yt-download-current`, `yt-download-choose`, `yt-download-default`, `yt-download-audio`, `yt-download-subs`, `yt-download-embed`, `yt-download-section`, `yt-related`, `yt-comments` , `yt-open-last`, `yt-refresh-cookies`, `yt-refresh-thumbnails`.




## Credits

- [Lunedor](https://github.com/Lunedor) for the original [mpv-youtube-search](https://github.com/Lunedor/mpv-youtube-search)
- [uosc](https://github.com/tomasklaen/uosc) , [youtube-upnext](https://github.com/cvzi/mpv-youtube-upnext/blob/main/youtube-upnext.lua), [mpv-quality-menu](https://github.com/christoph-heinrich/mpv-quality-menu) , [youtube-download.lua](https://github.com/cvzi/mpv-youtube-download/blob/main/youtube-download.lua)
- Claude AI

Feel free to use, edit, share for the community. Hopefully someone more capable in coding will take it and make it better in the future.
