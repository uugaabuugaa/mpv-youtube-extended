--[[
  mpv-youtube-search-extended
  Browse YouTube from inside mpv: search, your feeds and related videos shown as a thumbnail grid,
  with a right-click menu (play, append, copy link, download), channel / playlist views and a
  comments overlay for the playing video.

  REQUIREMENTS
    - mpv (a recent version)
    - yt-dlp and ffmpeg (on your PATH, or set yt_dlp_path / ffmpeg_path below)
    - uosc (optional, but the right-click menu, search popup and download / channel / related
      menus need it; without it set use_uosc = false)
    - For Home / Subscriptions / History / Watch Later / Liked / Related: a browser you are logged in
      to YouTube with (see `browser`). Search works without logging in.

  INSTALL
    1. Copy this file into your mpv "scripts" folder.
    2. Optional: create "script-opts/mpv-youtube-search.conf" in your mpv config folder and put only
       the options you want to change in it, one per line, without quotes around text values:
           browser=firefox
           download_dir=~/Videos/YouTube
           accent_color=CDBCFC
           page_buttons=no
       (the file name is always mpv-youtube-search.conf, whatever this script file is called).
       Booleans are yes / no. Everything is documented in the `opts` table below.

  DEFAULT KEYS (change them in `opts` or the conf file)
    Ctrl+Alt+s   search               Ctrl+y       feeds menu
    Ctrl+H       Home                 Ctrl+S       Subscriptions
    Ctrl+R       History              Ctrl+W       Watch Later
    Ctrl+L       Liked videos         Ctrl+Alt+r   Related videos (All)
    Ctrl+Alt+e   Related videos (Related tab)       Ctrl+Alt+c   comments overlay
    In the grid: arrows / mouse move = select, Enter / click = play or open, Shift+Enter /
    double-click = append, Ctrl+Enter = play and queue the rest, N / P = next / previous page,
    Ctrl+R = refresh, Ctrl+C = copy link, Backspace = back, Esc = close, right-click = menu.

  EXTRA ACTIONS FOR input.conf (no default key; "mpv-youtube-search-extended" = this file's name)
    CTRL+d script-binding mpv-youtube-search-extended/yt-download-menu
    Others: yt-download-current, yt-download-choose, yt-download-default, yt-download-audio,
    yt-download-subs, yt-download-embed, yt-download-section, yt-related, yt-open-last,
    yt-refresh-cookies, yt-refresh-thumbnails

  PRIVACY
    The script keeps cookies imported from your browser in "ytsearch_cookies.txt" and saved lists in
    "ytsearch_cache/" inside your mpv config folder. Never publish those, your API key (if you
    use one) or your cookie / browser profile paths.
]]

local input = require("mp.input")
local utils = require("mp.utils")
local msg = require("mp.msg")

--------------------------------------------------------------------------
-- Config
--------------------------------------------------------------------------

local opts = {
    -- Colours (RGB hex, e.g. "CDBCFC"). Message text stays black; these are the outlines / text colours.
    accent_color = "CDBCFC",   -- page title, video titles, selected box, nav buttons, outline of the top messages (lavender)
    meta_color = "F5DCF0",     -- channel / duration / views line and the help hints (light pink)
    error_color = "FF0000",    -- outline of "Failed" / "No results" messages (red)
    -- Optional overrides: leave "" to follow accent_color
    comments_header_color = "",       -- "Comments (40)" header
    comments_name_color = "",         -- commenter names
    feed_menu_selected_color = "",    -- highlighted row in the Ctrl+Y feeds menu

    ----------------------------------------------------------------------
    -- General
    ----------------------------------------------------------------------
    use_uosc = true,              -- use uosc menus: right-click menu, search popup, download / channel / related menus (needs the uosc script)
    uosc_search = true,           -- search box as a uosc popup (false = mpv's built-in text input)
    search_results_uosc = false,  -- true = search results as a uosc list instead of the grid
    yt_dlp_path = "yt-dlp",       -- yt-dlp executable: a name on your PATH or a full path (also supports "~~/yt-dlp.exe", relative to the mpv config folder)
    ffmpeg_path = "ffmpeg",       -- ffmpeg executable, used to make the grid thumbnails (same path rules)
    page_size = 8,                -- videos per grid page; the grid layout is 4 x 2, so keep this at 8

    ----------------------------------------------------------------------
    -- Login / cookies: needed for Home, Subscriptions, History, Watch Later, Liked, your playlist and
    -- Related. Search and playing videos work without them.
    -- The script imports the cookies from your browser with yt-dlp (--cookies-from-browser) into
    -- "ytsearch_cookies.txt" in your mpv config folder. Keep that file private (never commit it).
    ----------------------------------------------------------------------
    browser = "firefox",          -- browser you are logged in to YouTube with: firefox, chrome, chromium, edge, brave, opera, vivaldi, safari...
    browser_profile = "",         -- optional profile name or full profile folder path ("" = the browser's default profile); needed for Firefox forks / portable browsers
    cookie_path = "~~/cookies.txt",             -- optional ready-made cookies.txt (Netscape format) to use until the browser import finishes ("" = look for ~~/cookies.txt or ~~/yt_cookies.txt)
    cookie_refresh_hours = 1,    -- only re-import the browser cookies if the saved ones are older than this (0 = on every mpv start)

    ----------------------------------------------------------------------
    -- Keys (any mpv key name). More actions can be bound in input.conf, see the list at the top of this file.
    ----------------------------------------------------------------------
    search_key = "Ctrl+alt+s",      -- open the search box
    feed_key = "Ctrl+y",            -- open the feeds menu (Home / Subscriptions / History / ...)
    comments_key = "Ctrl+Alt+c",    -- toggles the comments overlay for the playing video

    ----------------------------------------------------------------------
    -- Comments overlay
    ----------------------------------------------------------------------
    comments_count = 80,            -- how many top-level comments to fetch
    comments_ask_sort = true,        -- true = ask "Top comments / New comments" in a menu each time; false = open the comments straight away using comments_sort
    comments_sort = "top",          -- "top" (most liked first) or "new" (newest first): used directly when comments_ask_sort is false, pre-selected in the menu when true
    comments_cache_minutes = 60,    -- keep fetched comments in memory this long (0 = off)
    comments_height = 0.90,         -- how far down the screen the panel reaches (0.3 - 0.95); every page is filled to this same height
    comments_char_width = 0.32,     -- average glyph width / font size; raise = wider panel, lower = pushes text further right
    comments_right_margin = 30,     -- pixels of empty space kept at the right edge (so long lines never get cut off)

    ----------------------------------------------------------------------
    -- What shows up in feeds and search
    ----------------------------------------------------------------------
    keep_playlists = true,   -- show playlists in feeds and search
    keep_mixes = true,       -- show mixes (RD...) in feeds and search
    keep_channels = true,    -- show channels in search (Enter on one opens a Latest / Most popular menu)

    ----------------------------------------------------------------------
    -- Saved lists: reopening a feed / search within this many minutes shows the saved list instead of
    -- fetching again (Ctrl+R on the grid always fetches fresh). 0 = off.
    ----------------------------------------------------------------------
    cache_ttl_home = 60,       -- minutes a saved Home list stays fresh (0 = off)
    cache_ttl_related = 60,   -- minutes a saved Related list stays fresh (0 = off)
    cache_ttl_search = 60,   -- minutes a saved search stays fresh (0 = off)
    cache_ttl_playlists = 60, -- minutes a saved playlist / mix grid stays fresh, opened or pasted (0 = off)
    cache_ttl_lists = 60,    -- minutes saved Subscriptions, History, Watch Later, Liked, your playlist, opened playlists/mixes and channel lists stay fresh (0 = off)
    playlist_url_grid = true, -- true = pasting / opening a playlist or mix URL shows it as a grid (playlist_video_count items) instead of playing the first video
    -- Related videos: how many results each option fetches (the "Related videos" submenu).
    -- Pages hold 8, so multiples of 8 fill every page. Saved lists keep their old size until
    -- they expire (cache_ttl_related) or you press Ctrl+R on the grid.
    related_count_all     = 80,   -- All
    related_count_tab     = 80,   -- Related
    related_count_search  = 80,   -- From your search
    related_count_channel = 80,   -- From channel
    related_count_recent  = 80,   -- Recently uploaded
    related_count_foryou  = 80,   -- For you
    -- How many videos each feed loads into its grid (8 per page; saved lists keep their old size until they expire or Ctrl+R)
    feed_count_home          = 80,
    feed_count_subscriptions = 80,
    feed_count_history       = 80,
    feed_count_watch_later   = 80,
    feed_count_liked         = 80,
    feed_count_my_playlist   = 80,   -- your own playlist (my_playlist_url)
    search_count = 80,   -- how many results a search fetches (8 per page)
    channel_video_count = 80,   -- how many videos a channel's Latest / Most popular list fetches
    playlist_video_count = 80, -- how many videos to load when you open a playlist or mix (Enter on it)

    -- View counts for grids that don't carry them (Home, Subscriptions...). Optional.
    -- Free key from Google Cloud Console: create a project, enable "YouTube Data API v3",
    -- Credentials > Create credentials > API key. With a key, ONE request fills a whole page.
    -- Never share or commit your key.
    youtube_api_key = "",
    views_fallback_single = false,   -- no key: look the videos up one by one instead (slow; false = don't look up)

    -- Your own extra playlist, shown as a feed ("" = no such feed). Paste the full playlist URL
    -- (the part after list= is the ID), e.g. "https://www.youtube.com/playlist?list=PLxxxxxxxx"
    my_playlist_url = "",
    my_playlist_label = "My playlist",   -- name of that feed in the menus

    ----------------------------------------------------------------------
    -- Right-click menu and downloads
    ----------------------------------------------------------------------
    download_dir = "~~desktop/",    -- folder downloads are saved to, e.g. "D:/Downloads/YouTube" or "~/Videos/YouTube" ("~~desktop/" = your Desktop)
    download_format = "bv*+ba/b",   -- yt-dlp -f format, e.g. "bv*[height<=1080]+ba/b" to cap at 1080p ("" = yt-dlp default)
    context_menu_show_video = true, -- true = selected video shown next to the menu, false = menu only

    -- Navigation button (right end of the grid's title line)
    page_buttons = true,            -- true = "<" ">" buttons on the right edge of the title line: previous / next page
    nav_menu_key = false,           -- true = G key opens a "Go to" menu (Search / Home / Watch Later / ...) while the grid is open

    -- Download submenu (right-click > Download)
    download_menu = true,           -- true = Download opens a submenu; false = old one-click download (uses download_format)
    download_same_quality = true,   -- submenu: "Same quality as playing video"
    download_choose_quality = true, -- submenu: "Choose quality..." (lists every video format of that video)

    -- MORE download functions: set to true to add them to the Download submenu
    download_default_quality = true, -- "Default quality" (uses download_format above)
    download_audio = true,           -- "Audio only"
    download_subtitles = true,       -- "Subtitles only"
    download_embed_subs = true,      -- "Video + subtitles" (subtitles embedded in the video)
    download_section = true,         -- "Download a section..." (type start-end, e.g. 1:30-2:45)
    download_playlist = true,        -- playlists / mixes get "Download whole playlist" in their right-click menu

    -- Download details
    download_filename = "%(title)s [%(id)s].%(ext)s", -- yt-dlp output template
    download_audio_format = "best",   -- best, mp3, m4a, opus, flac, wav, aac, vorbis
    download_audio_quality = "0",     -- 0 (best) .. 9 (worst), or a bitrate like 128K ("" = yt-dlp default)
    download_embed_thumbnail = true,  -- audio: embed the thumbnail as cover art
    download_add_metadata = false,    -- add title / artist tags to the file
    download_sub_lang = "en",         -- subtitle language(s), e.g. "en" or "en,fr"
    download_sub_auto = true,         -- also take auto-generated subtitles
    download_remux = "",              -- remux video into this container: "", "mkv", "mp4", "webm"...
    download_restrict_filenames = false, -- ASCII-only filenames without spaces
    download_archive = "",            -- yt-dlp --download-archive file ("" = off)
}

(require("mp.options")).read_options(opts, "mpv-youtube-search")

-- RGB hex -> ASS colour ("&HBBGGRR&"); the first valid value wins, so an empty override falls back to the accent
do
    local function ass_col(...)
        for _, h in ipairs({ ... }) do
            local r, g, b = tostring(h or ""):match("^#?(%x%x)(%x%x)(%x%x)$")
            if r then return "&H" .. b .. g .. r .. "&" end
        end
        return "&HFFFFFF&"
    end
    opts.c_accent = ass_col(opts.accent_color, "CDBCFC")
    opts.c_meta = ass_col(opts.meta_color, "F5DCF0")
    opts.c_error = ass_col(opts.error_color, "FF0000")
    opts.c_comments_header = ass_col(opts.comments_header_color, opts.accent_color, "CDBCFC")
    opts.c_comments_name = ass_col(opts.comments_name_color, opts.accent_color, "CDBCFC")
    opts.c_feed_sel = ass_col(opts.feed_menu_selected_color, opts.accent_color, "CDBCFC")
end

local function resolve_path(path)
    if path and path:sub(1, 3) == "~~/" then
        return mp.command_native({"expand-path", path})
    end
    return path
end

opts.yt_dlp_path = resolve_path(opts.yt_dlp_path)
opts.ffmpeg_path = resolve_path(opts.ffmpeg_path)

local THUMB_W, THUMB_H = 320, 180
local COLS = 4
local BASE_ID = 1
local EXPECTED_SIZE = THUMB_W * THUMB_H * 4
local GRID_WIDTH, GRID_HEIGHT = 1360, 900
local MAX_THUMB_CACHE_BYTES = 64 * 1024 * 1024

--------------------------------------------------------------------------
-- Feed config
--------------------------------------------------------------------------

-- Your extra playlist (set my_playlist_url / my_playlist_label in the options; empty URL = no such feed)
local MY_PLAYLIST_LABEL = opts.my_playlist_label
local MY_PLAYLIST_URL = opts.my_playlist_url

-- NOTE: the browse_id / playlist_url fields below are informational only.
-- The URLs that are actually opened live in FEED_URLS_BY_KEY further down
-- (edit them there; MY_PLAYLIST_URL above feeds both).
local FEEDS = {
    {
        key = "home",
        label = "Home / Recommended",
        browse_id = "FEwhat_to_watch",
    },
    {
        key = "subscriptions",
        label = "Subscriptions",
        browse_id = "FEsubscriptions",
    },
    {
        key = "history",
        label = "Watch history",
        browse_id = "FEhistory",
    },
    {
        key = "watch_later",
        label = "Watch Later",
        playlist_url = "https://www.youtube.com/playlist?list=WL",
    },
    {
        key = "liked",
        label = "Liked videos",
        playlist_url = "https://www.youtube.com/playlist?list=LL",
    },
    {
        key = "my_playlist",
        label = MY_PLAYLIST_LABEL,
        playlist_url = MY_PLAYLIST_URL,
    },
    -- The six related entries below are shown as ONE "Related videos" menu item with a submenu
    {
        key = "related_all",
        label = "Related videos (All)",
        short = "All", hint = "everything YouTube suggests", icon = "playlist_add",
        related = "all", group = "related",
    },
    {
        key = "related_tab",
        label = "Related videos (Related tab)",
        short = "Related", hint = "the Related chip", icon = "queue",
        related = "tab", group = "related",
    },
    {
        key = "related_search",
        label = "Related videos (From your search)",
        short = "From your search", hint = "the From your search chip", icon = "search",
        related = "search", group = "related",
    },
    {
        key = "related_channel",
        label = "Related videos (From channel)",
        short = "From channel", hint = "more from this video's channel", icon = "video_library",
        related = "channel", group = "related",
    },
    {
        key = "related_recent",
        label = "Related videos (Recently uploaded)",
        short = "Recently uploaded", hint = "the Recently uploaded chip", icon = "schedule",
        related = "recent", group = "related",
    },
    {
        key = "related_foryou",
        label = "Related videos (For you)",
        short = "For you", hint = "the For you chip", icon = "person",
        related = "foryou", group = "related",
    },
}

-- no playlist URL set: leave the "My playlist" feed out of every menu
if MY_PLAYLIST_URL == "" then
    for i = #FEEDS, 1, -1 do
        if FEEDS[i].key == "my_playlist" then table.remove(FEEDS, i) end
    end
end

local FEED_URLS_BY_KEY = {
    home = "https://www.youtube.com/feed/recommended",
    subscriptions = "https://www.youtube.com/feed/subscriptions",
    history = "https://www.youtube.com/feed/history",
    watch_later = "https://www.youtube.com/playlist?list=WL",
    liked = "https://www.youtube.com/playlist?list=LL",
    my_playlist = MY_PLAYLIST_URL,
}

local function get_feed_url(feed_key)
    return FEED_URLS_BY_KEY[feed_key]
end

local feed_menu_key = opts.feed_key or "Ctrl+alt+y"
local direct_feed_keys = {
    home = "Ctrl+H",
    subscriptions = "Ctrl+S",
    history = "Ctrl+R",
    watch_later = "Ctrl+W",
    liked = "Ctrl+L",
    related_all = "Ctrl+Alt+r",
    related_tab = "Ctrl+Alt+e",
}
--------------------------------------------------------------------------
-- Paths & Cookie handling
--------------------------------------------------------------------------

local is_windows = package.config:sub(1,1) == "\\"
local thumb_dir = mp.command_native({"expand-path", "~~/"}) .. "/ytsearch_bgra"
thumb_dir = thumb_dir:gsub("\\", "/")

if not utils.file_info(thumb_dir) then
    if is_windows then
        os.execute('mkdir "' .. thumb_dir:gsub("/", "\\") .. '" 2>nul')
    else
        os.execute('mkdir -p "' .. thumb_dir .. '"')
    end
end

local temp_cookie_file = nil
local cookies_ready = false
local cookies_refresh_failed = false


local function cookie_stamp_path(path)
    return path .. ".stamp"
end

-- yt-dlp rewrites the cookie file every time it runs (searches, feeds...), so the
-- file's modified time says nothing about when the BROWSER cookies were last
-- imported. A small stamp file records that moment instead.
local function cookie_file_is_fresh(path)
    local hours = tonumber(opts.cookie_refresh_hours) or 0
    if hours <= 0 then return false end
    local info = utils.file_info(path)
    if not info or not info.is_file or (info.size or 0) == 0 then
        return false
    end
    local f = io.open(cookie_stamp_path(path), "r")
    if not f then return false end
    local ts = tonumber(f:read("*l"))
    f:close()
    if not ts then return false end
    return (os.time() - ts) < hours * 3600
end

local function refresh_cookies_from_browser(callback, force)
    local tmp_base = mp.command_native({"expand-path", "~~/"})
    tmp_base = tmp_base:gsub("\\", "/")
    local tmp_path = tmp_base .. "/ytsearch_cookies.txt"

    -- Saved cookies are still fresh: reuse them, skip the yt-dlp refresh
    if not force and cookie_file_is_fresh(tmp_path) then
        msg.info("YT-Search: Cookies are less than " .. opts.cookie_refresh_hours
            .. "h old, skipping refresh: " .. tmp_path)
        temp_cookie_file = tmp_path
        cookies_ready = true
        callback(tmp_path, true)
        return
    end


    local browser_arg = opts.browser or "firefox"
    if opts.browser_profile and opts.browser_profile ~= "" then
        browser_arg = browser_arg .. ":" .. opts.browser_profile
    end

    -- Move the old file aside before every real refresh (automatic or manual).
    -- yt-dlp loads browser cookies first and the --cookies file second, and the
    -- file wins on conflicts, so leaving a stale file in place makes it override
    -- the fresh browser cookies.
    local backup_path = tmp_path .. ".bak"
    local moved_old = false
    -- A previous refresh was interrupted (e.g. mpv closed mid-refresh), leaving only
    -- the .bak: put it back first so the old cookies aren't lost if this refresh fails too.
    if not utils.file_info(tmp_path) and utils.file_info(backup_path) then
        os.rename(backup_path, tmp_path)
    end
    os.remove(backup_path)
    moved_old = os.rename(tmp_path, backup_path) and true or false
    if not moved_old and utils.file_info(tmp_path) then
        -- rename failed (file in use?): try deleting it so stale cookies can't win
        if not os.remove(tmp_path) then
            msg.warn("YT-Search: could not move/delete old cookie file; refresh may keep stale cookies")
        end
    end

    local args = {
        opts.yt_dlp_path,
        "--cookies-from-browser", browser_arg,
        "--cookies", tmp_path,
        "--no-warnings",
        "--simulate",
        "--no-playlist",
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
    }

    msg.info("YT-Search: Refreshing cookies via yt-dlp --cookies-from-browser=" .. browser_arg)

    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        args = args,
        capture_stdout = true,
        capture_stderr = true,
    }, function(success, res)
        if not success or not res or res.status ~= 0 then
            msg.warn("Cookie refresh failed; keeping existing cookie file if present.")
            if res and res.stderr and res.stderr ~= "" then
                msg.warn("yt-dlp: " .. res.stderr)
            end
            if moved_old then
                os.remove(tmp_path)
                os.rename(backup_path, tmp_path)
            end

            cookies_refresh_failed = true
            cookies_ready = true

            callback(nil)
            return
        end
        local new_info = utils.file_info(tmp_path)
        if not new_info or (new_info.size or 0) == 0 then
            -- yt-dlp exited fine but wrote no cookies: treat as failure, restore old
            msg.warn("Cookie refresh produced no cookie file; keeping previous one.")
            os.remove(tmp_path)
            if moved_old then os.rename(backup_path, tmp_path) end
            cookies_refresh_failed = true
            cookies_ready = true
            callback(nil)
            return
        end
        if moved_old then os.remove(backup_path) end
        local sf = io.open(cookie_stamp_path(tmp_path), "w")
        if sf then sf:write(tostring(os.time())); sf:close() end
        temp_cookie_file = tmp_path
        msg.info("YT-Search: Refreshed cookies -> " .. tmp_path)
        cookies_ready = true
        callback(tmp_path)
    end)
end

local function get_existing_cookie_file()
    if opts.cookie_path and opts.cookie_path ~= "" then
        return resolve_path(opts.cookie_path)
    end
    local cands = {
        mp.command_native({"expand-path", "~~/cookies.txt"}),
        mp.command_native({"expand-path", "~~/yt_cookies.txt"}),
        "cookies.txt",
        "yt_cookies.txt",
    }

    for _, path in ipairs(cands) do
        local f = io.open(path, "r")
        if f then f:close() return path end
    end
    return nil
end

temp_cookie_file = get_existing_cookie_file()

if temp_cookie_file then
    msg.info("YT-Search: Using existing cookie file: " .. temp_cookie_file)
else
    msg.warn("YT-Search: No cookie file found yet.")
end

-- Keep this false until the refresh subprocess finishes.
cookies_ready = false

local page_cache = {}

local function clear_cache()
    page_cache = {}
end



--------------------------------------------------------------------------
-- Persistent disk cache (shared by all mpv instances)
--------------------------------------------------------------------------

local disk_cache_dir = mp.command_native({"expand-path", "~~/"}):gsub("\\", "/") .. "/ytsearch_cache"

if not utils.file_info(disk_cache_dir) then
    if is_windows then
        os.execute('mkdir "' .. disk_cache_dir:gsub("/", "\\") .. '" 2>nul')
    else
        os.execute('mkdir -p "' .. disk_cache_dir .. '"')
    end
end

-- feed key -> minutes the saved list stays fresh. Add more feeds here,
-- e.g.  subscriptions = 15,
local feed_cache_minutes = {
    home = opts.cache_ttl_home,
    related_all = opts.cache_ttl_related,
    related_tab = opts.cache_ttl_related,
    related_search = opts.cache_ttl_related,
    related_foryou = opts.cache_ttl_related,
    related_channel = opts.cache_ttl_related,
    related_recent = opts.cache_ttl_related,
    search = opts.cache_ttl_search,
    subscriptions = opts.cache_ttl_lists,
    history = opts.cache_ttl_lists,
    watch_later = opts.cache_ttl_lists,
    liked = opts.cache_ttl_lists,
    my_playlist = opts.cache_ttl_lists,
    playlist = opts.cache_ttl_playlists,   -- a playlist / mix opened with Enter or pasted as a URL
    channel = opts.cache_ttl_lists,    -- a channel's Latest / Most popular
}

local force_refresh = false   -- set briefly by Ctrl+R to skip the disk cache

local refreshing = false   -- true while a Ctrl+R fetch is running

local KEEP_FIELDS = { "id", "title", "channel", "uploader", "duration",
                      "dur_str", "url", "ie_key", "_type", "webpage_url","thumb_url",
                      "channel_follower_count", "timestamp", "view_count" }

-- bump when the saved fields change; older saved lists are then ignored and refetched
-- (2 = view_count is saved)
local DISK_CACHE_VERSION = 3

local function disk_cache_path(feed_key, vid)
    local name = feed_key .. (vid and ("_" .. vid) or "")
    name = name:gsub("[^%w_%-]", "_")
    return disk_cache_dir .. "/" .. name .. ".json"
end

local function disk_cache_save(feed_key, vid, entries)
    if (feed_cache_minutes[feed_key] or 0) <= 0 then return end
    if type(entries) ~= "table" or #entries == 0 then return end

    local slim = {}
    for i, e in ipairs(entries) do
        local o = {}
        for _, k in ipairs(KEEP_FIELDS) do
            if e[k] ~= nil then o[k] = e[k] end
        end
        slim[i] = o
    end

    local json = utils.format_json({ ts = os.time(), v = DISK_CACHE_VERSION, entries = slim })
    if not json then return end

    local f = io.open(disk_cache_path(feed_key, vid), "wb")
    if not f then return end
    f:write(json)
    f:close()
end

-- returns entries, age_in_seconds  (or nil if missing/expired)
local function disk_cache_load(feed_key, vid)
    local minutes = feed_cache_minutes[feed_key] or 0
    if minutes <= 0 then return nil end

    local f = io.open(disk_cache_path(feed_key, vid), "rb")
    if not f then return nil end
    local raw = f:read("*a")
    f:close()

    local ok, data = pcall(utils.parse_json, raw)
    if not ok or type(data) ~= "table" or type(data.entries) ~= "table"
       or #data.entries == 0 or data.v ~= DISK_CACHE_VERSION then
        return nil
    end

    local age = os.time() - (tonumber(data.ts) or 0)
    if age > minutes * 60 then return nil end

    msg.info("YT-Search: disk cache hit for " .. feed_key .. " (" .. math.floor(age / 60) .. " min old)")
    return data.entries, age
end

-- delete saved lists older than 7 days (one file is saved per video for Related)
local function cleanup_disk_cache()
    local files = utils.readdir(disk_cache_dir, "files") or {}
    local cutoff = os.time() - 7 * 24 * 3600
    for _, name in ipairs(files) do
        if name:match("%.json$") then
            local path = disk_cache_dir .. "/" .. name
            local info = utils.file_info(path)
            if info and info.mtime and info.mtime < cutoff then
                os.remove(path)
            end
        end
    end
end

cleanup_disk_cache()




-- Turns a search query into a short filename-safe id.
-- Case and extra spaces are ignored ("Lo-fi  Beats" == "lo-fi beats").
local function search_cache_id(query)
    local q = tostring(query or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
    local h1, h2 = 5381, 52711
    for i = 1, #q do
        local b = q:byte(i)
        h1 = (h1 * 33 + b) % 4294967296
        h2 = (h2 * 131 + b) % 4294967296
    end
    return string.format("%08x%08x", h1, h2)
end




local function cleanup_thumbnail_cache()
    local files = utils.readdir(thumb_dir, "files") or {}
    local cached = {}
    local total_size = 0

    for _, name in ipairs(files) do
        if name:match("%.bgra$") then
            local path = thumb_dir .. "/" .. name
            local info = utils.file_info(path)
            if info and info.size then
                total_size = total_size + info.size
                table.insert(cached, {
                    path = path,
                    size = info.size,
                    mtime = info.mtime or 0,
                })
            end
        end
    end

    if total_size <= MAX_THUMB_CACHE_BYTES then return end

    table.sort(cached, function(left, right)
        return left.mtime < right.mtime
    end)

    for _, file in ipairs(cached) do
        if total_size <= MAX_THUMB_CACHE_BYTES then break end
        if os.remove(file.path) then
            total_size = total_size - file.size
        end
    end
end

local function get_bgra_path(vid_id, page)
    return thumb_dir .. "/" .. tostring(vid_id) .. "_p" .. tostring(page) .. ".bgra"
end

local function get_thumb_key(vid_id, page)
    return tostring(vid_id) .. "_p" .. tostring(page)
end

--------------------------------------------------------------------------
-- InnerTube helpers (kept, but no longer used for feeds)
--------------------------------------------------------------------------

local function get_sapisid_from_cookies(cookie_file)
    if not cookie_file then
        msg.error("InnerTube: cookie_file is nil")
        return nil
    end

    local f = io.open(cookie_file, "r")
    if not f then
        msg.error("InnerTube: cannot open cookie file: " .. cookie_file)
        return nil
    end

    local sapisid = nil
    for line in f:lines() do
        if not line:match("^#") and line:match("%S") then
            local fields = {}
            for field in line:gmatch("%S+") do
                table.insert(fields, field)
            end
            if #fields >= 7 then
                local name = fields[6]
                local value = fields[7]
                if name == "SAPISID" or name == "__Secure-3PAPISID" or name == "__Secure-1PAPISID" then
                    sapisid = value
                    msg.info("InnerTube: found SAPISID-like cookie: " .. name)
                end
            end
        end
    end
    f:close()

    if not sapisid then
        msg.error("InnerTube: no SAPISID / __Secure-3PAPISID / __Secure-1PAPISID found in " .. cookie_file)
    end

    return sapisid
end

local function compute_sapisid_hash(sapisid, origin, callback)
    local now = tostring(os.time())
    local raw_str = now .. " " .. sapisid .. " " .. origin

    msg.info("InnerTube: computing SAPISIDHASH")

    local cmd
    if is_windows then
        local ps_script = string.format(
            "$bytes = [System.Text.Encoding]::UTF8.GetBytes('%s'); " ..
            "$hash = [System.Security.Cryptography.SHA1]::Create().ComputeHash($bytes); " ..
            "[System.BitConverter]::ToString($hash).Replace('-','').ToLower()",
            raw_str:gsub("'", "''")
        )
        cmd = { "powershell", "-NoProfile", "-NonInteractive", "-Command", ps_script }
    else
        local escaped = raw_str:gsub("'", "'\\''")
        cmd = { "sh", "-c", "printf '%s' '" .. escaped .. "' | sha1sum | awk '{print $1}'" }
    end

    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        args = cmd,
        capture_stdout = true,
        capture_stderr = true,
    }, function(success, res)
        if not success then
            msg.error("InnerTube: subprocess failed for SHA1")
            callback(nil)
            return
        end
        local stdout = res.stdout or ""
        local stderr = res.stderr or ""
        local hash = stdout:gsub("%s+", "")

        if hash == "" or #hash ~= 40 then
            msg.error("InnerTube: invalid SHA1 output: stdout=" .. stdout .. " stderr=" .. stderr)
            callback(nil)
            return
        end

        msg.info("InnerTube: SAPISIDHASH computed")
        callback(now .. "_" .. hash)
    end)
end

local function find_continuation(node, depth)
    if type(node) ~= "table" then return nil end
    if (depth or 0) > 30 then return nil end

    if node.continuationCommand and node.continuationCommand.token then
        return node.continuationCommand.token
    end
    if node.continuationEndpoint and node.continuationEndpoint.continuationCommand then
        local cmd = node.continuationEndpoint.continuationCommand
        if cmd.token then return cmd.token end
    end
    if node.continuation then
        return node.continuation
    end

    local containers = {
        node.onResponseReceivedActions,
        node.onResponseReceivedEndpoints,
        node.contents,
        node.tabs,
        node.sectionListRenderer and node.sectionListRenderer.contents,
        node.itemSectionRenderer and node.itemSectionRenderer.contents,
        node.twoColumnBrowseResults and node.twoColumnBrowseResults.tabs,
        node.twoColumnBrowseResults,
        node.richGridRenderer and node.richGridRenderer.contents,
    }

    for _, container in ipairs(containers) do
        if type(container) == "table" then
            if #container > 0 then
                for _, item in ipairs(container) do
                    local t = find_continuation(item, (depth or 0) + 1)
                    if t then return t end
                end
            else
                local t = find_continuation(container, (depth or 0) + 1)
                if t then return t end
            end
        end
    end

    for _, v in pairs(node) do
        if type(v) == "table" then
            local t = find_continuation(v, (depth or 0) + 1)
            if t then return t end
        end
    end

    return nil
end

local function fetch_innertube_feed(browse_id, continuation_token, callback)
    -- No longer used for feeds; kept if you want to experiment later.
    msg.warn("InnerTube fetch called but disabled for feeds.")
    callback({}, nil)
end

--------------------------------------------------------------------------
-- State & UI
--------------------------------------------------------------------------

local ov_ass = mp.create_osd_overlay("ass-events")

local state = {
    active = false,
    mode = "search",
    query = nil,
    page = 1,
    results = {},
    raw_entries = {},
    cursor = 1,
    fetching = false,
    thumbnail_status = {},
    saved_geometry = nil,
    feedback = nil,
    feedback_timer = nil,
    continuation = nil,
}

local feedback_ass = mp.create_osd_overlay("ass-events")

local function clear_feedback()
    feedback_ass:remove()
end

-- Error text drawn on ov_ass has no key to dismiss it, so clear it automatically
-- (unless a new search/feed has started or the grid is open by then).
local function clear_ov_later(seconds)
    mp.add_timeout(seconds or 3, function()
        if not state.active and not state.fetching then
            ov_ass:remove()
        end
    end)
end

local standalone_timer = nil
local function show_standalone_feedback(text, seconds)
    local osd_w = mp.get_property_number("osd-width") or 1280
    local osd_h = mp.get_property_number("osd-height") or 720

    feedback_ass.res_x = osd_w
    feedback_ass.res_y = osd_h
    feedback_ass.data = string.format(
        "{\\an5\\pos(%d,%d)}" ..
        "{\\fs30\\b1\\1c&000000&\\3c" .. opts.c_accent .. "\\bord3}" ..
        "%s",
        math.floor(osd_w / 2),
        math.floor(osd_h / 2),
        (tostring(text):gsub("\\", "\\\239\187\191"):gsub("{", "\\{"):gsub("}", "\\}"):gsub("\n", "\\N"))
    )
    feedback_ass:update()

    if standalone_timer then standalone_timer:kill() end   -- an older message must not wipe this one
    standalone_timer = mp.add_timeout(seconds or 3, function()
        standalone_timer = nil
        feedback_ass:remove()
    end)
end

local shown_overlays = {}   -- slot -> "x,y,path" of what is currently displayed

local function clear_overlays()
    for i = 1, opts.page_size do
        mp.commandv("overlay-remove", BASE_ID + i)
    end
    shown_overlays = {}
end

local function resize_for_grid()
    if state.saved_geometry or mp.get_property_bool("fullscreen", false)
    or mp.get_property_bool("window-maximized", false) then
        return
    end

    local window_width = mp.get_property_number("osd-width") or mp.get_property_number("window-width")
    local window_height = mp.get_property_number("osd-height") or mp.get_property_number("window-height")
    if window_width and window_height and window_width >= GRID_WIDTH and window_height >= GRID_HEIGHT then
        return
    end

    local target_width = math.max(GRID_WIDTH, window_width or GRID_WIDTH)
    local target_height = math.max(GRID_HEIGHT, window_height or GRID_HEIGHT)
    state.saved_geometry = mp.get_property("geometry") or ""
    mp.set_property("geometry", target_width .. "x" .. target_height)
end

local function restore_window()
    if state.saved_geometry then
        mp.set_property("geometry", state.saved_geometry)
        state.saved_geometry = nil
    end
end


-- Hide uosc elements only while the grid is open (uosc's own settings are untouched)
local UOSC_HIDE = "pause_indicator,buffering_indicator,idle_indicator"

local function hide_uosc_elements()
    mp.commandv("script-message", "yt-grid-state", "open")   -- lets other scripts (subtitle_style) step aside
    mp.commandv("script-message-to", "uosc", "disable-elements", mp.get_script_name(), UOSC_HIDE)
end

local function show_uosc_elements()
    mp.commandv("script-message", "yt-grid-state", "closed")
    mp.commandv("script-message-to", "uosc", "disable-elements", mp.get_script_name(), "")
end




local function show_feedback(text, seconds)
    state.feedback = text
    if state.feedback_timer then state.feedback_timer:kill() end
    state.feedback_timer = mp.add_timeout(seconds or 2.5, function()
        state.feedback = nil
        state.feedback_timer = nil
        if state.active then draw_grid() end
    end)
    draw_grid()
end

local function escape_ass(str)
    if not str then return "" end
    str = str:gsub("\\", "\\\239\187\191")   -- backslash + zero-width char (same as mpv's own scripts)
    str = str:gsub("{", "\\{")
    str = str:gsub("}", "\\}")
    return str
end

local function fmt_duration(sec)
    if not sec then return "" end
    sec = math.floor(sec)
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
    return string.format("%d:%02d", m, s)
end

local function fmt_count(n)
    n = tonumber(n)
    if not n then return nil end
    local t
    if n >= 1000000 then t = string.format("%.1fM", n / 1000000)
    elseif n >= 1000 then t = string.format("%.1fK", n / 1000)
    else t = tostring(math.floor(n)) end
    return (t:gsub("%.0([MK])$", "%1"))
end

-- Upload time (unix timestamp) -> "10hr ago", "3d ago", "2w ago", "4mo ago", "1yr ago"
local function fmt_age(ts)
    ts = tonumber(ts)
    if not ts or ts <= 0 then return nil end
    local d = os.time() - ts
    if d < 0 then d = 0 end
    if d < 60 then return "just now" end
    if d < 3600 then return math.floor(d / 60) .. "min ago" end
    if d < 86400 then return math.floor(d / 3600) .. "hr ago" end
    if d < 604800 then return math.floor(d / 86400) .. "d ago" end
    if d < 2592000 then return math.floor(d / 604800) .. "w ago" end
    if d < 31557600 then return math.floor(d / 2592000) .. "mo ago" end
    return math.floor(d / 31557600) .. "yr ago"
end

local function entry_url(entry)
    local u = entry.url or ""
    local id = entry.id or ""

    -- Mix: needs a video id plus the list id, or it can't be opened
    local list_id = id:find("^RD") and id or u:match("[?&]list=(RD[%w_-]+)")
    if list_id then
        if u:match("[?&]v=[%w_-]+") then
            return u   -- already has a video id
        end
        if #list_id == 13 then   -- "RD" + 11-char video id
            return "https://www.youtube.com/watch?v=" .. list_id:sub(3, 13) .. "&list=" .. list_id
        end
        return "https://www.youtube.com/playlist?list=" .. list_id
    end

    if u:match("^https?://") then
        return u
    end

    if id ~= "" then
        if entry.ie_key == "YoutubePlaylist" or entry._type == "playlist" then
            return "https://www.youtube.com/playlist?list=" .. id
        end
        return "https://www.youtube.com/watch?v=" .. id
    end

    return entry.webpage_url or entry.url
end



-- "video", "mix", "playlist", "channel" or "other"
local function classify(e)
    local id = e.id or ""
    if id == "" then return "other" end
    if id:find("^RD") and #id > 11 then return "mix" end   -- real video ids are 11 chars
    local url = e.url or ""
    if (id:find("^UC") and #id == 24) or url:find("/channel/", 1, true) or url:find("/@", 1, true) then
        return "channel"
    end
    if #id ~= 11 then return "playlist" end
    return "video"
end

-- "UC..." channel id of an entry (nil if it can't be worked out)
local function channel_id_of(e)
    local id = e.id or ""
    if id:find("^UC") and #id == 24 then return id end
    return (e.url or ""):match("/channel/(UC[%w_-]+)")
end

local function thumb_url_for(e)
    if e.id and #e.id == 11 then return nil end

    -- channels: use the avatar (it gets padded into the 16:9 slot)
    if classify(e) == "channel" and type(e.thumbnails) == "table" then
        for i = #e.thumbnails, 1, -1 do
            local u = e.thumbnails[i] and e.thumbnails[i].url
            if type(u) == "string" and u ~= "" then
                if u:sub(1, 2) == "//" then u = "https:" .. u end   -- YouTube sends avatars without a scheme
                u = u:gsub("=s%d+", "=s240", 1)   -- ask for a bigger avatar
                return u
            end
        end
    end

    -- mix urls usually look like watch?v=<first video>&list=RD...
    local vid = (e.url or ""):match("[?&]v=([%w_-]+)")
    if vid and #vid == 11 then
        return "https://i.ytimg.com/vi/" .. vid .. "/mqdefault.jpg"
    end

    -- plain RD<videoid> mix ids
    if e.id and e.id:find("^RD") and #e.id >= 13 then
        local seed = e.id:sub(3, 13)
        if seed:match("^[%w_-]+$") then
            return "https://i.ytimg.com/vi/" .. seed .. "/mqdefault.jpg"
        end
    end

    -- playlists: only accept real video thumbnails, not the grey placeholder
    if type(e.thumbnails) == "table" then
        for i = #e.thumbnails, 1, -1 do
            local u = e.thumbnails[i] and e.thumbnails[i].url
            if u and u:find("/vi/", 1, true) then return u end
        end
    end
    return nil
end

local function filter_entries(entries)
    local out = {}
    for _, e in ipairs(entries or {}) do
        local kind = classify(e)
        local keep = kind == "video"
            or (kind == "mix" and opts.keep_mixes)
            or (kind == "playlist" and opts.keep_playlists)
            or (kind == "channel" and opts.keep_channels)
        if keep then
            e.thumb_url = e.thumb_url or thumb_url_for(e)
            table.insert(out, e)
        end
    end
    return out
end


local function resolve_first_video(e, callback)
    local args = { opts.yt_dlp_path, "--no-warnings", "--flat-playlist",
                   "--playlist-items", "1", "--print", "id", entry_url(e) }
    if temp_cookie_file then
        table.insert(args, 2, "--cookies")
        table.insert(args, 3, temp_cookie_file)
    end
    mp.command_native_async({
        name = "subprocess", playback_only = false, args = args,
        capture_stdout = true, capture_stderr = true,
    }, function(success, res)
        if success and res and res.status == 0 and res.stdout then
            local id = res.stdout:match("^%s*([%w_-]+)")
            if id and #id == 11 then
                e.thumb_url = "https://i.ytimg.com/vi/" .. id .. "/mqdefault.jpg"
            end
        end
        callback()
    end)
end

--------------------------------------------------------------------------
-- Thumbnails
--------------------------------------------------------------------------



local ROUND_CORNERS = true
local CORNER_RADIUS = 14

local thumb_filter
if ROUND_CORNERS then
    local r = CORNER_RADIUS
    local m = string.format(
        "if(gt(abs(W/2-X),W/2-%d)*gt(abs(H/2-Y),H/2-%d),clip(%d-hypot(%d-(W/2-abs(W/2-X)),%d-(H/2-abs(H/2-Y)))+0.5,0,1),1)",
        r, r, r, r, r)
    thumb_filter = string.format(
        "scale=%d:%d,format=gbrap,geq=r='r(X,Y)*(%s)':g='g(X,Y)*(%s)':b='b(X,Y)*(%s)':a='255*(%s)',format=bgra",
        THUMB_W, THUMB_H, m, m, m, m)
else
    thumb_filter = "scale=" .. THUMB_W .. ":" .. THUMB_H
end

-- Channel avatars are square: fit them to the slot height and pad the sides
local avatar_filter = (thumb_filter:gsub("^scale=%d+:%d+",
    string.format("scale=-2:%d,pad=%d:%d:(ow-iw)/2:0:color=0x1c1c1c", THUMB_H, THUMB_W, THUMB_H)))



local function fetch_thumbnail(vid_id, page, url)
    if not vid_id or not page then return end
    local out_file = get_bgra_path(vid_id, page)

    local f = io.open(out_file, "r")
    if f then
        local size = f:seek("end")
        f:close()
        if size and size >= EXPECTED_SIZE then
            state.thumbnail_status[get_thumb_key(vid_id, page)] = "ready"
            if state.active and state.page == page then draw_grid() end
            return
        end
    end

    state.thumbnail_status[get_thumb_key(vid_id, page)] = "loading"

    local thumb_base = thumb_dir .. "/" .. tostring(vid_id) .. "_p" .. tostring(page)
    local thumb_jpg = thumb_base .. ".jpg"

    local img_url = url or ("https://i.ytimg.com/vi/" .. vid_id .. "/mqdefault.jpg")
    local curl_args = { "curl", "-s", "-L", "-o", thumb_jpg, img_url }

    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        capture_stdout = false,
        capture_stderr = true,
        args = curl_args,
    }, function(success, res)
        if not success or not res or res.status ~= 0 then
            state.thumbnail_status[get_thumb_key(vid_id, page)] = "failed"
            if state.active and state.page == page then draw_grid() end
            return
        end

        local ffmpeg_args = {
            opts.ffmpeg_path,
            "-y", "-hide_banner", "-loglevel", "error",
            "-i", thumb_jpg,
            "-vf", (img_url:find("/vi/", 1, true) and thumb_filter or avatar_filter),
            "-f", "rawvideo", "-pix_fmt", "bgra", out_file,
        }

        mp.command_native_async({
            name = "subprocess",
            playback_only = false,
            capture_stdout = false,
            capture_stderr = true,
            args = ffmpeg_args,
        }, function(ffmpeg_success, ffmpeg_res)
            os.remove(thumb_jpg)
            if not ffmpeg_success or not ffmpeg_res or ffmpeg_res.status ~= 0 then
                state.thumbnail_status[get_thumb_key(vid_id, page)] = "failed"
                if state.active and state.page == page then draw_grid() end
            elseif state.active and state.page == page then
                state.thumbnail_status[get_thumb_key(vid_id, page)] = "ready"
                draw_grid()
            else
                state.thumbnail_status[get_thumb_key(vid_id, page)] = "ready"
            end
        end)
    end)
end

--------------------------------------------------------------------------
-- Grid rendering(edited)
--------------------------------------------------------------------------

local UTF8_CHAR = "[\1-\127\194-\244][\128-\191]*"
local NARROW_CHARS = "iljtfI.,:;'!|()[]/-"
local WIDE_CHARS = "WMmw@"

-- Estimated on-screen width (px) of one UTF-8 character in the bold 18pt title font
local function char_width(ch)
    local n = #ch
    if n == 1 then
        if ch == " " then return 3.6 end
        if NARROW_CHARS:find(ch, 1, true) then return 3.8 end
        if WIDE_CHARS:find(ch, 1, true) then return 10.5 end
        if ch:match("%u") then return 8.6 end
        return 6.9
    elseif n == 2 then
        return 7.5
    else
        return 14.7   -- Hangul / CJK / emoji
    end
end

local function text_width(str, scale)
    local w = 0
    for ch in str:gmatch(UTF8_CHAR) do w = w + char_width(ch) end
    return w * (scale or 1)
end

-- Always trims the text and appends "..." (never cuts through a character)
local function ellipsize(str, max_px, scale)
    scale = scale or 1
    local dots = 3 * char_width(".") * scale
    local out, w = {}, 0
    for ch in str:gmatch(UTF8_CHAR) do
        local cw = char_width(ch) * scale
        if w + cw + dots > max_px then break end
        out[#out + 1] = ch
        w = w + cw
    end
    return (table.concat(out):gsub("%s+$", "")) .. "..."
end

local function fit_ellipsis(str, max_px, scale)
    if text_width(str, scale) <= max_px then return str end
    return ellipsize(str, max_px, scale)
end

local function wrap_title(title, max_px, max_lines)
    local lines = {}
    local line, line_w, last_space = {}, 0, nil

    local function flush(keep_n)
        local kept = {}
        for i = 1, keep_n do kept[i] = line[i] end
        table.insert(lines, (table.concat(kept):gsub("%s+$", "")))
        local rest = {}
        for i = keep_n + 1, #line do rest[#rest + 1] = line[i] end
        line, line_w, last_space = rest, 0, nil
        for i, c in ipairs(line) do
            line_w = line_w + char_width(c)
            if c == " " then last_space = i end
        end
    end

    for ch in title:gmatch(UTF8_CHAR) do
        if not (ch == " " and #line == 0) then
            local w = char_width(ch)
            if line_w + w > max_px and ch ~= " " then
                flush(last_space or #line)
            end
            if not (ch == " " and #line == 0) then
                line[#line + 1] = ch
                line_w = line_w + w
                if ch == " " then last_space = #line end
            end
        end
    end
    if #line > 0 then flush(#line) end

    if #lines > max_lines then
        local kept = {}
        for i = 1, max_lines do kept[i] = lines[i] end
        kept[max_lines] = ellipsize(kept[max_lines], max_px, 1)
        lines = kept
    end
    for i, l in ipairs(lines) do lines[i] = escape_ass(l) end   -- escape the text, not the break below
    return table.concat(lines, "\\N")  -- ASS line break
end





-- ASS path for a rounded rectangle (w x h, corner radius r)
local function rounded_path(w, h, r)
    local k = r * 0.5523
    local p = {
        string.format("m %.1f 0", r),
        string.format("l %.1f 0", w - r),
        string.format("b %.1f 0 %.1f %.1f %.1f %.1f", w - r + k, w, r - k, w, r),
        string.format("l %.1f %.1f", w, h - r),
        string.format("b %.1f %.1f %.1f %.1f %.1f %.1f", w, h - r + k, w - r + k, h, w - r, h),
        string.format("l %.1f %.1f", r, h),
        string.format("b %.1f %.1f %.1f %.1f %.1f %.1f", r - k, h, 0, h - r + k, 0, h - r),
        string.format("l 0 %.1f", r),
        string.format("b 0 %.1f %.1f 0 %.1f 0", r - k, r - k, r),
    }
    return table.concat(p, " ")
end




-- Mouse state (declared before draw_grid, which reads menu_open)
local mouse = {
    menu_open = false,    -- the right-click uosc menu is open (grid keys/mouse are unbound meanwhile)
    nav = false,          -- ...and it is the navigation menu (the whole grid steps aside, no video stays)
    menu_idx = nil,       -- grid slot the menu was opened for
    menu_entry = nil,     -- ...and the entry in it
    followup = nil,       -- type of a follow-up menu (e.g. the quality list) that took over from the menu just used; the grid stays aside until it closes
    choose_token = 0,     -- bumped whenever a quality menu starts or closes, so a late yt-dlp answer is ignored
    timer = nil,          -- pending single click (waits to see if a double click follows)
    timer_idx = nil,
    ignore_until = 0,     -- swallows the extra event mpv may send for the 2nd click of a double click
    video_offset = 220,   -- px between the selected video and the window centre while the menu is open
                          -- (uosc centres its menu; raise this if the video overlaps the menu)
}

-- Which grid slots get drawn. While the right-click menu is open the grid steps aside
-- (mpv draws thumbnails above uosc's menu): only the selected video stays, or nothing.
local function visible_slots(n)
    local out = {}
    for i = 1, n do
        if not mouse.menu_open or (opts.context_menu_show_video and i == state.cursor and not mouse.nav) then
            out[#out + 1] = i
        end
    end
    return out
end

-- Footer help: shown as a "?" icon, full key list appears on hover
local hint_box = { x1 = 0, y1 = 0, x2 = 0, y2 = 0 }
local hint_hover = false

-- Navigation button (right end of the title line)
local nav_box = { close = { x1 = 0, y1 = 0, x2 = 0, y2 = 0 }, refresh = { x1 = 0, y1 = 0, x2 = 0, y2 = 0 }, prev = { x1 = 0, y1 = 0, x2 = 0, y2 = 0 }, next = { x1 = 0, y1 = 0, x2 = 0, y2 = 0 } }
local nav_hover = false   -- false, "refresh", "prev" or "next" (the page button under the pointer)
local open_nav_menu   -- defined with the uosc menus at the bottom

-- Grids you came from (search results -> playlist -> ...), so Backspace / ESC can go back
local back_stack = {}

-- The grid that was open most recently (kept in memory for "Open last window")
local last_grid = nil

-- playlist / mix URLs this script appended itself on purpose: let mpv expand those normally
local playlist_bypass = {}

-- true when ESC should step back one grid instead of closing: you are inside a
-- channel list or playlist / mix that you opened from another grid
local function esc_goes_back()
    return (state.mode == "channel" or state.mode == "playlist") and #back_stack > 0
end

function draw_grid()
    if not state.active then return end

    local osd_w = mp.get_property_number("osd-width") or 1280
    local osd_h = mp.get_property_number("osd-height") or 720

    ov_ass.res_x = osd_w
    ov_ass.res_y = osd_h

    local PAD_X = math.floor((osd_w - (COLS * THUMB_W)) / (COLS + 1))
    if PAD_X < 10 then PAD_X = 10 end
    local START_X = PAD_X

    local PAD_Y = 100
    local TOTAL_H = (2 * THUMB_H) + PAD_Y
    local START_Y = math.floor((osd_h - TOTAL_H) / 2) - 30   -- grid sits higher so the help text clears the timeline
    -- where the selected video sits while the right-click menu is open (left of the centred menu)
    local focus_x = math.max(20, math.floor(osd_w / 2) - mouse.video_offset - THUMB_W)
    local focus_y = math.floor(osd_h / 2) - math.floor((THUMB_H + 80) / 2)

    local ass = string.format("{\\an7\\pos(0,0)}{\\1a&H15&}{\\1c&H000000&}{\\p1}m 0 0 l %d 0 l %d %d l 0 %d{\\p0}\n", osd_w, osd_w, osd_h, osd_h)

    local head_y = math.max(10, START_Y - 70)

    local title_text
    if state.mode == "search" then
        title_text = "⌕ Search: " .. escape_ass(fit_ellipsis(tostring(state.query), osd_w * 0.55, 40 / 18))
    elseif state.mode == "channel" then
        local csort, _, _, cname = tostring(state.query):match("^(%w+)|([^|]*)|([^|]*)|(.*)$")
        title_text = "👤 " .. escape_ass(cname or "Channel") .. " - " .. (csort == "popular" and "Most popular" or "Latest")
    elseif state.mode == "playlist" then
        local pkind, _, pname = tostring(state.query):match("^(%w+)|([^|]*)|(.*)$")
        pname = fit_ellipsis(pname or "Playlist", osd_w * 0.62, 40 / 18)
        title_text = (pkind == "mix" and "📻 Mix: " or "📋 ") .. escape_ass(pname)
    else
        local feed_label = "Feed"
        for _, f in ipairs(FEEDS) do
            if f.key == state.query then
                feed_label = f.label
                break
            end
        end
        title_text = "📺 " .. feed_label
    end

    if not mouse.menu_open then
        ass = ass .. string.format("{\\an7\\pos(%d,%d)}{\\fs40\\b1\\1a&H00&\\1c" .. opts.c_accent .. "}%s (Page %d){\\b0}\n", START_X, head_y, title_text, state.page)
    end

    for _, b in pairs(nav_box) do b.x1, b.y1, b.x2, b.y2 = 0, 0, 0, 0 end
    if opts.page_buttons and not mouse.menu_open then
        local D, GAP = 34, 10
        local ny = head_y + 7
        local nx = osd_w - PAD_X - D        -- ">"
        local px = nx - GAP - D             -- "<"
        local function page_button(which, bx, enabled)
            local b = nav_box[which]
            b.x1, b.y1, b.x2, b.y2 = bx, ny, bx + D, ny + D
            local hot = enabled and nav_hover == which
            local col = enabled and opts.c_accent or "&H606060&"
            local fg = hot and "&H000000&" or col
            -- circle: outline, filled while hovered
            ass = ass .. string.format("{\\an7\\pos(%d,%d)}{\\1a&H%s&\\1c" .. opts.c_accent .. "\\3a&H00&\\3c%s\\bord2\\shad0}{\\p1}%s{\\p0}\n",
                bx, ny, hot and "00" or "FF", col, rounded_path(D, D, D / 2))
            -- chevron
            local path, ox, oy
            if which == "close" then
                path = "m 1 0 l 7 6 l 13 0 l 14 1 l 8 7 l 14 13 l 13 14 l 7 8 l 1 14 l 0 13 l 6 7 l 0 1"
                ox, oy = bx + math.floor(D / 2) - 7, ny + math.floor((D - 14) / 2)
            elseif which == "refresh" then
                -- circular arrow: a 280 degree ring + an arrow head
                local cx, cy, Ro, Ri = 10, 10, 7.4, 4.8
                local a0, a1 = math.rad(45), math.rad(325)
                local pts = {}
                local steps = 18
                for k = 0, steps do
                    local a = a0 + (a1 - a0) * k / steps
                    pts[#pts + 1] = string.format("%.1f %.1f", cx + Ro * math.cos(a), cy + Ro * math.sin(a))
                end
                for k = steps, 0, -1 do
                    local a = a0 + (a1 - a0) * k / steps
                    pts[#pts + 1] = string.format("%.1f %.1f", cx + Ri * math.cos(a), cy + Ri * math.sin(a))
                end
                local Rm = (Ro + Ri) / 2
                local ex, ey = cx + Rm * math.cos(a1), cy + Rm * math.sin(a1)
                local tx, ty = -math.sin(a1), math.cos(a1)        -- direction of travel
                local rx, ry = math.cos(a1), math.sin(a1)         -- radial direction
                path = "m " .. pts[1] .. " l " .. table.concat(pts, " ", 2)
                    .. string.format(" m %.1f %.1f l %.1f %.1f %.1f %.1f",
                        ex + rx * 4.2, ey + ry * 4.2,
                        ex + tx * 6.2, ey + ty * 6.2,
                        ex - rx * 4.2, ey - ry * 4.2)
                ox, oy = bx + math.floor(D / 2) - 10, ny + math.floor(D / 2) - 10
            else
                path = which == "prev" and "m 7 0 l 9 2 l 4 7 l 9 12 l 7 14 l 0 7"
                                        or "m 2 0 l 0 2 l 5 7 l 0 12 l 2 14 l 9 7"
                ox, oy = bx + math.floor(D / 2) - 4, ny + math.floor((D - 14) / 2)
            end
            ass = ass .. string.format("{\\an7\\pos(%d,%d)}{\\1a&H00&\\1c%s\\bord0\\shad0}{\\p1}%s{\\p0}\n",
                ox, oy, fg, path)
        end
        page_button("close", px - 2 * (GAP + D), true)
        page_button("refresh", px - GAP - D, true)
        page_button("prev", px, state.page > 1)
        page_button("next", nx, true)
    end

    local fb = state.feedback or (refreshing and "Refreshing... wait a moment")
    if fb then
        ass = ass .. string.format("{\\an8\\pos(%d,55)}{\\fs24\\b1\\1c&000000&\\3c" .. opts.c_accent .. "\\3a&H00&\\bord3} %s {\\b0}\n", math.floor(osd_w / 2), (escape_ass(fb):gsub("\n", "\\N")))
    end

    

    for _, i in ipairs(visible_slots(math.min(#state.results, opts.page_size))) do
        local e = state.results[i]
        local col = (i - 1) % COLS
        local row = math.floor((i - 1) / COLS)

        local x = START_X + col * (THUMB_W + PAD_X)
        local y = START_Y + row * (THUMB_H + PAD_Y)
        if mouse.menu_open then x, y = focus_x, focus_y end

        local has_image = false
        if e.id then
            local bgra_path = get_bgra_path(e.id, state.page)
            local f = io.open(bgra_path, "r")
            if f then
                local size = f:seek("end")
                f:close()
                if size and size >= EXPECTED_SIZE then
                    local sig = math.floor(x) .. "," .. math.floor(y) .. "," .. bgra_path
                    if shown_overlays[i] ~= sig then
                        mp.commandv("overlay-add", BASE_ID + i, math.floor(x), math.floor(y), bgra_path, 0, "bgra", THUMB_W, THUMB_H, THUMB_W * 4)
                        shown_overlays[i] = sig
                    end
                    has_image = true
                end
            end
        end

        if not has_image then
                if shown_overlays[i] then
                mp.commandv("overlay-remove", BASE_ID + i)
                shown_overlays[i] = nil
            end
            local thumb_status = e.id and state.thumbnail_status[get_thumb_key(e.id, state.page)] or "failed"
            local placeholder = thumb_status == "loading" and "Loading..." or "No Image"
            ass = ass .. string.format("{\\an7\\pos(%d,%d)}{\\1a&H00&}{\\1c&H222222&}{\\p1}%s{\\p0}\n", x, y, rounded_path(THUMB_W, THUMB_H, CORNER_RADIUS))
            ass = ass .. string.format("{\\an7\\pos(%d,%d)}{\\fs26\\1c&H777777&}%s\n", x + (THUMB_W/2) - 45, y + (THUMB_H/2) - 15, placeholder)
        end

        -- solid black box behind the title + channel text
        -- ass = ass .. string.format("{\\an7\\pos(%d,%d)}{\\1a&H00&\\1c&H000000&\\bord0\\shad0}{\\p1}m 0 0 l %d 0 l %d %d l 0 %d{\\p0}\n", x, y + THUMB_H + 4, THUMB_W, THUMB_W, 85, 85)

        local title = wrap_title(e.title or "(no title)", (THUMB_W - 12) * 18 / 22, 2) -- already ASS-escaped

        local clip_tag = string.format("\\clip(%d,%d,%d,%d)", x, 0, x + THUMB_W - 5, osd_h)
        ass = ass .. string.format("{\\an7\\pos(%d,%d)%s}{\\fs22\\b1\\1a&H00&\\1c" .. opts.c_accent .. "}%s\n", x, y + THUMB_H + 10, clip_tag, title)

        local kind = classify(e)
        local dur = e.dur_str or (e.duration and e.duration > 0 and fmt_duration(e.duration))
            or (kind == "mix" and "MIX") or (kind == "playlist" and "PLAYLIST") or "VIDEO"
        local clock = "⏱ "
        if kind == "channel" then
            local subs = fmt_count(e.channel_follower_count)
            dur = "CHANNEL" .. (subs and (" • " .. subs .. " subs") or "")
            clock = ""
        else
            -- upload age on the right of the duration:  ⏱ 5:00 | 📅 10hr ago
            local age = fmt_age(e.timestamp)
            if age then dur = dur .. " | 📅 " .. age end
            -- view count at the end:  | 👁 1.2M  (only for videos that have one)
            if kind == "video" then
                local views = (e.view_count and e.view_count > 0) and fmt_count(e.view_count) or nil   -- no "0": it usually means unknown
                if views then dur = dur .. " | 👁 " .. views end
            end
        end

        -- the channel name gets whatever width is left on the line (max 190px)
        local tail_w = text_width("👤  | " .. clock .. dur, 14 / 18)
        local channel = fit_ellipsis(e.channel or e.uploader or "",
            math.max(60, math.min(190, THUMB_W - 10 - tail_w)), 14 / 18)
        channel = escape_ass(channel)
        ass = ass .. string.format("{\\an7\\pos(%d,%d)%s}{\\fs14\\b0\\1c" .. opts.c_meta .. "}👤 %s | %s%s\n", x, y + THUMB_H + 62, clip_tag, channel, clock, dur) --edited

        if i == state.cursor then
            local bx, by = x - 4, y - 4
            local bw, bh = THUMB_W + 8, THUMB_H + 8
            ass = ass .. string.format("{\\an7\\pos(%d,%d)}{\\3c" .. opts.c_accent .. "\\3a&H00&}{\\bord4}{\\1a&HFF&}{\\p1}%s{\\p0}\n", bx, by, rounded_path(bw, bh, CORNER_RADIUS + 4))
        end
    end



    if mouse.menu_open then   -- take the other thumbnails off the screen
        for i = 1, opts.page_size do
            if shown_overlays[i] and not (opts.context_menu_show_video and i == state.cursor and not mouse.nav) then
                mp.commandv("overlay-remove", BASE_ID + i)
                shown_overlays[i] = nil
            end
        end
    end

    for i = math.min(#state.results, opts.page_size) + 1, opts.page_size do
        if shown_overlays[i] then
            mp.commandv("overlay-remove", BASE_ID + i)
            shown_overlays[i] = nil
        end
    end



    if not mouse.menu_open then   -- no footer help while the menu is open
    local footer_y = START_Y + (2 * (THUMB_H + PAD_Y)) - 15
    -- "?" help icon (hover to reveal the key list)
    local HS = 10
    local hy = footer_y + 6
    hint_box.x1, hint_box.y1 = START_X - 4, hy - 4
    hint_box.x2, hint_box.y2 = START_X + HS + 4, hy + HS + 4
    if hint_hover then
        -- filled light circle, dark "?"
        ass = ass .. string.format("{\\an7\\pos(%d,%d)}{\\1a&H00&\\1c" .. opts.c_meta .. "\\bord0\\shad0}{\\p1}%s{\\p0}\n",
            START_X, hy, rounded_path(HS, HS, HS / 2))
        ass = ass .. string.format("{\\an5\\pos(%d,%d)}{\\fs12\\b1\\1a&H00&\\1c&H000000&\\bord0\\shad0}?{\\b0}\n",
            START_X + HS / 2, hy + HS / 2)
        ass = ass .. string.format("{\\an4\\pos(%d,%d)}{\\fs14\\i1\\1a&H00&\\1c" .. opts.c_meta .. "}[Arrows] Navigate  [Enter] Play/Open  [Ctrl+Enter] Play+Queue  [Shift+Enter] Append  [N] Next Page  [P] Prev Page  [Ctrl+R] Refresh  [Ctrl+C] Copy Link  %s{\\i0}\n",
            START_X + HS + 10, hy + HS / 2,
            esc_goes_back() and "[ESC/Bksp] Back" or "[Bksp] Back  [ESC] Close")
        ass = ass .. string.format("{\\an4\\pos(%d,%d)}{\\fs14\\i1\\1a&H00&\\1c" .. opts.c_meta .. "}[Hover] Select  [Click] Play/Open  [Double-click] Append  [Right-click] Menu: Play / Append / Copy link / Download{\\i0}\n",
            START_X + HS + 10, hy + HS / 2 + 16)   -- second help line sits right under the first
    else
        -- thin muted outline circle
        ass = ass .. string.format("{\\an7\\pos(%d,%d)}{\\1a&HFF&\\3a&H00&\\3c&HA0A0A0&\\bord1\\shad0}{\\p1}%s{\\p0}\n",
            START_X, hy, rounded_path(HS, HS, HS / 2))
        ass = ass .. string.format("{\\an5\\pos(%d,%d)}{\\fs11\\b1\\1a&H00&\\1c&HA0A0A0&\\bord0\\shad0}?{\\b0}\n",
            START_X + HS / 2, hy + HS / 2)
    end

    end

    -- mpv.conf's osd-border-style=background-box would put a dark box behind every text / icon:
    -- switch the box, outline and shadow off at the start of each event (later tags still win)
    ass = ("\n" .. ass):gsub("\n{", "\n{\\bord0\\shad0\\xbord0\\ybord0\\xshad0\\yshad0\\3a&HFF&\\4a&HFF&"):sub(2)
    ov_ass.data = ass
    ov_ass:update()
end

--------------------------------------------------------------------------
-- Navigation & control
--------------------------------------------------------------------------

-- Every key / mouse binding the grid adds while it is open
local GRID_KEYS = {
    "grid-up", "grid-down", "grid-left", "grid-right", "grid-enter", "grid-append",
    "grid-playrest", "grid-back", "grid-esc", "grid-next", "grid-prev", "grid-refresh",
    "grid-copy", "grid-click", "grid-click-dbl", "grid-rclick", "grid-nav",
}

local function unbind_grid_keys()
    for _, name in ipairs(GRID_KEYS) do mp.remove_key_binding(name) end
end

local function close_grid()
    if state.active and state.mode and state.query then
        local bs = {}
        for i, v in ipairs(back_stack) do bs[i] = v end
        last_grid = { mode = state.mode, query = state.query, page = state.page or 1, back = bs }
    end
    state.active = false
    hint_hover = false
    nav_hover = false
    mouse.nav = false
    state.pending_cursor = nil
    ov_ass:remove()
    clear_overlays()
    if state.feedback_timer then state.feedback_timer:kill() end
    state.feedback = nil
    state.feedback_timer = nil
    restore_window()
    show_uosc_elements()
    if mouse.timer then mouse.timer:kill() end
    mouse.timer, mouse.timer_idx = nil, nil
    mouse.menu_open = false
    unbind_grid_keys()
end

local function move_cursor(dx, dy)
    local idx = state.cursor - 1
    local col = idx % COLS
    local row = math.floor(idx / COLS)

    col = (col + dx) % COLS

    local max_rows = math.ceil(#state.results / COLS)
    if max_rows == 0 then return end
    row = (row + dy) % max_rows

    local new_idx = row * COLS + col + 1
    if new_idx > #state.results then
        new_idx = #state.results
    end

    state.cursor = new_idx
    draw_grid()
end

local open_channel_menu   -- defined with the uosc menus at the bottom
local fetch_and_render       -- defined further down

local going_back = false

local function push_back()
    if state.active and state.mode and state.query then
        table.insert(back_stack, { mode = state.mode, query = state.query,
                                   page = state.page, cursor = state.cursor })
    end
end

local function execute_selection(append)
    local e = state.results[state.cursor]
    if not e then return end

    local url = entry_url(e)
    if not url then
        show_feedback("No URL for this item")
        return
    end

    -- Enter on a channel: pick Latest / Most popular in a uosc menu
    if not append and classify(e) == "channel" and opts.use_uosc and open_channel_menu then
        local name = e.title or e.channel or e.uploader or "Channel"
        local cid = channel_id_of(e) or ""
        push_back()
        close_grid()
        open_channel_menu(url, name, cid)
        return
    end

    -- Enter on a playlist or mix: show every video inside it as a grid (nothing starts playing)
    local ekind = classify(e)
    if not append and (ekind == "playlist" or ekind == "mix") then
        if state.fetching then return end
        local name = e.title or "Playlist"
        push_back()
        fetch_and_render("playlist", ekind .. "|" .. url .. "|" .. name, 1)
        return
    end

    if append then
        playlist_bypass[url] = true
        mp.commandv("loadfile", url, "append-play")
        show_feedback("Added to playlist: " .. (e.title or url))
    else
        mp.commandv("loadfile", url, "replace")
        back_stack = {}
        close_grid()
    end
end




local function copy_to_clipboard(text, callback)
    if is_windows then
        mp.command_native_async({
            name = "subprocess",
            playback_only = false,
            capture_stdout = true,
            capture_stderr = true,
            args = {
                "powershell", "-NoProfile", "-NonInteractive", "-Command",
                "Set-Clipboard -Value '" .. (text:gsub("'", "''")) .. "'",
            },
        }, function(success, res)
            callback(success and res and res.status == 0)
        end)
    else
        -- needs a recent mpv with clipboard support
        callback(mp.set_property("clipboard/text", text) == true)
    end
end

local function copy_selected_link()
    local e = state.results[state.cursor]
    if not e then return end

    local url = entry_url(e)
    if not url then return end

    copy_to_clipboard(url, function(ok)
        if not state.active then return end
        if ok then
            show_feedback("Link copied: " .. url)
        else
            show_feedback("Copy failed (see console)")
        end
    end)
end




local open_uosc_results

-- Backspace: return to the previous grid (e.g. the search results) with the cursor where it was
local function go_back()
    if not state.active or state.fetching then return end
    local prev = table.remove(back_stack)
    if not prev then
        show_feedback("Nothing to go back to")
        return
    end
    going_back = true
    state.restore_cursor = prev.cursor
    fetch_and_render(prev.mode, prev.query, prev.page)
    going_back = false
end

-- A playlist / mix / channel load that ESC can cancel. While it runs, ESC aborts the
-- download and returns to the grid you came from (or just closes if there was none).
local current_load = nil

local function finish_load_job(job)
    if current_load == job then
        current_load = nil
        mp.remove_key_binding("load-cancel")
    end
end

local function cancel_load()
    local job = current_load
    if not job then return end
    job.cancelled = true
    current_load = nil
    mp.remove_key_binding("load-cancel")
    if job.handle and mp.abort_async_command then
        pcall(mp.abort_async_command, job.handle)
    end
    state.fetching = false
    refreshing = false

    local prev = table.remove(back_stack)
    if prev then
        going_back = true
        state.restore_cursor = prev.cursor
        fetch_and_render(prev.mode, prev.query, prev.page)
        going_back = false
    else
        back_stack = {}
        close_grid()
    end
end

local function start_load_job()
    if current_load then finish_load_job(current_load) end
    local job = { cancelled = false }
    current_load = job
    mp.add_forced_key_binding("ESC", "load-cancel", cancel_load)
    return job
end

-- Ctrl+Enter: play the selected video and queue every video after it
local function play_from_here()
    local e = state.results[state.cursor]
    if not e then return end
    local url = entry_url(e)
    if not url then
        show_feedback("No URL for this item")
        return
    end
    local idx = (state.page - 1) * opts.page_size + state.cursor
    mp.commandv("loadfile", url, "replace")
    for i = idx + 1, #state.raw_entries do
        local n = state.raw_entries[i]
        if classify(n) == "video" then
            local u = entry_url(n)
            if u then mp.commandv("loadfile", u, "append") end
        end
    end
    back_stack = {}
    close_grid()
end

--------------------------------------------------------------------------
-- Mouse: hover selects, click plays, double-click appends, right-click menu
--------------------------------------------------------------------------

local CELL_H = THUMB_H + 80   -- thumbnail + the title / channel lines under it

-- Which grid slot (1..page_size) is under pixel mx,my? Same layout maths as draw_grid().
local function item_at(mx, my)
    local osd_w = mp.get_property_number("osd-width") or 1280
    local osd_h = mp.get_property_number("osd-height") or 720
    local PAD_X = math.max(10, math.floor((osd_w - COLS * THUMB_W) / (COLS + 1)))
    local PAD_Y = 100
    local START_X = PAD_X
    local START_Y = math.floor((osd_h - (2 * THUMB_H + PAD_Y)) / 2) - 30

    for i = 1, math.min(#state.results, opts.page_size) do
        local x = START_X + ((i - 1) % COLS) * (THUMB_W + PAD_X)
        local y = START_Y + math.floor((i - 1) / COLS) * (THUMB_H + PAD_Y)
        if mx >= x and mx <= x + THUMB_W and my >= y and my <= y + CELL_H then
            return i
        end
    end
    return nil
end

local function hovered_index()
    local pos = mp.get_property_native("mouse-pos")
    if not pos or not pos.hover then return nil end
    return item_at(pos.x, pos.y)
end

-- message on the grid if it is open, otherwise centred on the video
local function notify(text, seconds)
    if state.active then
        show_feedback(text, seconds)
    else
        show_standalone_feedback(text, seconds or 4)
    end
end

-- A message that stays until wait_end() (used while the quality list is being fetched)
local function wait_begin(text)
    if state.active then
        if state.feedback_timer then state.feedback_timer:kill(); state.feedback_timer = nil end
        state.feedback = text
        draw_grid()
    else
        show_standalone_feedback(text, 300)
    end
end

local function wait_end(text)
    if state.active then
        if state.feedback == text then
            state.feedback = nil
            draw_grid()
        end
    elseif standalone_timer then
        standalone_timer:kill(); standalone_timer = nil
        feedback_ass:remove()
    end
end

local function short_title(e)
    return fit_ellipsis(e.title or "video", 700, 24 / 18)
end

--------------------------------------------------------------------------
-- Downloads
--------------------------------------------------------------------------

local function dl_dir()
    return mp.command_native({ "expand-path", opts.download_dir or "~~desktop/" }) or opts.download_dir
end

local function nonempty(v) return v ~= nil and tostring(v):match("%S") ~= nil end

-- yt-dlp format of the video that is playing right now: the ytdl-format in use
-- (profiles / quality menu), else its height, else nil
local function playing_format()
    for _, prop in ipairs({ "options/ytdl-format", "ytdl-format" }) do
        local f = mp.get_property(prop)
        if nonempty(f) then return f end
    end
    local h = mp.get_property_number("video-params/h")
    if h and h > 0 then
        return string.format("bv*[height<=?%d]+ba/b[height<=?%d]/b", h, h)
    end
    return nil
end

local function default_dl_format()
    return nonempty(opts.download_format) and opts.download_format or nil
end

-- start_download(url, title, job)
--   job.kind   = "video" | "audio" | "subs" | "embed" | "section" | "playlist" | "playlist_audio"
--   job.format = yt-dlp -f string (video kinds)
--   job.section = "*start-end" (section)
local function start_download(url, title, job)
    job = job or {}
    local kind = job.kind or "video"
    local is_playlist = kind:find("^playlist") ~= nil
    local args = { opts.yt_dlp_path, "--no-warnings", is_playlist and "--yes-playlist" or "--no-playlist" }
    local function add(...)
        for _, a in ipairs({ ... }) do args[#args + 1] = a end
    end

    if opts.download_restrict_filenames then add("--restrict-filenames") end
    if nonempty(opts.download_archive) then add("--download-archive", opts.download_archive) end

    local tpl = nonempty(opts.download_filename) and opts.download_filename or "%(title)s [%(id)s].%(ext)s"
    if is_playlist then tpl = "%(playlist_title)s/" .. tpl end
    if kind == "section" and job.suffix then
        tpl = tpl:gsub("%.%%%(ext%)s$", "") .. " [" .. job.suffix .. "].%(ext)s"
    end
    add("-o", utils.join_path(dl_dir(), tpl))

    if kind == "audio" or kind == "playlist_audio" then
        add("-f", "ba/b", "-x")
        if nonempty(opts.download_audio_format) then add("--audio-format", opts.download_audio_format) end
        if nonempty(opts.download_audio_quality) then add("--audio-quality", opts.download_audio_quality) end
        if opts.download_embed_thumbnail then add("--embed-thumbnail") end
        if opts.download_add_metadata then add("--add-metadata") end
    elseif kind == "subs" then
        add("--skip-download", "--write-subs", "--sub-langs", opts.download_sub_lang or "en")
        if opts.download_sub_auto then add("--write-auto-subs") end
    else
        if nonempty(job.format) then add("-f", job.format) end
        if kind == "embed" then
            add("--embed-subs", "--sub-langs", opts.download_sub_lang or "en")
            if opts.download_sub_auto then add("--write-auto-subs") end
        elseif kind == "section" then
            add("--download-sections", job.section)
        end
        if nonempty(opts.download_remux) then add("--remux-video", opts.download_remux) end
        if opts.download_add_metadata then add("--add-metadata") end
    end

    if nonempty(opts.ffmpeg_path) and opts.ffmpeg_path ~= "ffmpeg" then
        add("--ffmpeg-location", opts.ffmpeg_path)
    end
    if temp_cookie_file then add("--cookies", temp_cookie_file) end
    if kind ~= "subs" then add("--print", "after_move:filepath") end   -- tells us where the file ended up
    add(url)

    local name = fit_ellipsis(title or "video", 700, 24 / 18)
    local verb = ({ audio = "audio", playlist_audio = "audio playlist", subs = "subtitles",
                    embed = "video + subtitles", section = "section", playlist = "playlist" })[kind] or "video"
    msg.info("YT-Search: downloading (" .. kind .. ") " .. url .. " -> " .. tostring(dl_dir()))
    msg.info("YT-Search: " .. table.concat(args, " "))
    notify("Downloading " .. verb .. ": " .. name)

    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        args = args,
        capture_stdout = true,
        capture_stderr = true,
    }, function(success, res)
        if success and res and res.status == 0 then
            msg.info("YT-Search: download finished: " .. url)
            -- last printed line = full path of the saved file (yt-dlp --print after_move:filepath)
            local saved
            for line in tostring(res.stdout or ""):gmatch("[^\r\n]+") do saved = line end
            local where = tostring(dl_dir())
            if saved and saved:match("[\\/]") then
                where = saved:gsub("[\\/][^\\/]*$", "")
            end
            notify("Downloaded " .. verb .. ": " .. name .. "\nSaved to: " .. where, 7)
        else
            msg.error("YT-Search: download failed: " .. tostring(res and res.stderr))
            notify("Download failed (see console)", 5)
        end
    end)
end

-- old one-click download (download_menu = false)
local function download_entry(e)
    local url = entry_url(e)
    if not url then
        notify("No URL for this item")
        return
    end
    start_download(url, e.title, { kind = "video", format = default_dl_format() })
end

-- Fetch the list of formats of one video (yt-dlp -J)
local function fetch_formats(url, callback)
    local args = { opts.yt_dlp_path, "--no-warnings", "--no-playlist", "-J" }
    if temp_cookie_file then
        args[#args + 1] = "--cookies"
        args[#args + 1] = temp_cookie_file
    end
    args[#args + 1] = url
    mp.command_native_async({
        name = "subprocess", playback_only = false, args = args,
        capture_stdout = true, capture_stderr = true,
    }, function(success, res)
        if success and res and res.status == 0 and res.stdout then
            local data = utils.parse_json(res.stdout)
            if data and data.formats then
                callback(data)
                return
            end
        end
        msg.error("YT-Search: format list failed: " .. tostring(res and res.stderr))
        callback(nil)
    end)
end

local function fmt_size(n)
    if not n then return nil end
    if n >= 1024 ^ 3 then return string.format("%.2f GiB", n / 1024 ^ 3) end
    return string.format("%.0f MiB", n / 1024 ^ 2)
end

-- uosc items for "Choose quality": best, then every video format (highest first)
local function format_items(data, url, title)
    local self = mp.get_script_name()
    -- Videos with many audio tracks (auto-dubbed languages) list the same video stream once per track:
    -- keep one row per real choice (same size / fps / container / codec / bitrate / HDR), preferring the
    -- copy that knows its file size. The download uses "<id>+bestaudio", so the copies are interchangeable.
    local vids, seen = {}, {}
    for _, f in ipairs(data.formats or {}) do
        if f.format_id and f.vcodec and f.vcodec ~= "none"
           and f.ext ~= "mhtml" and f.protocol ~= "mhtml" then
            local key = table.concat({
                tostring(f.height or f.resolution or ""), tostring(f.fps or ""), tostring(f.ext),
                tostring(f.vcodec), tostring(math.floor((f.tbr or 0) + 0.5)),
                tostring(f.dynamic_range or ""), tostring(f.acodec and f.acodec ~= "none"),
            }, "|")
            local at = seen[key]
            if not at then
                vids[#vids + 1] = f
                seen[key] = #vids
            elseif not (vids[at].filesize or vids[at].filesize_approx) and (f.filesize or f.filesize_approx) then
                vids[at] = f
            end
        end
    end
    table.sort(vids, function(a, b)
        local ah, bh = a.height or 0, b.height or 0
        if ah ~= bh then return ah > bh end
        local af, bf = a.fps or 0, b.fps or 0
        if af ~= bf then return af > bf end
        return (a.tbr or 0) > (b.tbr or 0)
    end)

    local items = {
        {
            title = "Best available", hint = default_dl_format() or "bv*+ba/b", icon = "star",
            value = { "script-message-to", self, "yt-dl-run", "video", url, title or "",
                      default_dl_format() or "bv*+ba/b" },
        },
    }
    for _, f in ipairs(vids) do
        local res = f.height and (f.height .. "p" .. ((f.fps and f.fps > 30) and math.floor(f.fps + 0.5) or ""))
            or f.resolution or f.format_id
        if f.dynamic_range and f.dynamic_range ~= "SDR" then res = res .. " " .. f.dynamic_range end
        local parts = { f.ext }
        local codec = f.vcodec:match("^[^%.]+")
        if codec then parts[#parts + 1] = codec end
        if f.tbr then parts[#parts + 1] = string.format("%.1f Mbps", f.tbr / 1000) end
        local size = fmt_size(f.filesize or f.filesize_approx)
        if size then parts[#parts + 1] = (f.filesize and "" or "~") .. size end
        local has_audio = f.acodec and f.acodec ~= "none"
        items[#items + 1] = {
            title = res,
            hint = table.concat(parts, ", "),
            value = { "script-message-to", self, "yt-dl-run", "video", url, title or "",
                      has_audio and f.format_id or (f.format_id .. "+bestaudio/" .. f.format_id) },
        }
    end
    return items
end

-- The Download submenu items (used by the right-click menu and the playing-video bindings)
local function download_items(url, title)
    local self = mp.get_script_name()
    local function run(kind, fmt)
        return { "script-message-to", self, "yt-dl-run", kind, url, title or "", fmt or "" }
    end
    local items = {}
    if opts.download_same_quality then
        local h = mp.get_property_number("video-params/h")
        items[#items + 1] = {
            title = "Current video quality",
            hint = (h and h > 0 and (h .. "p")) or "default",
            icon = "play_circle_filled",
            value = run("video", playing_format() or default_dl_format()),
        }
    end
    if opts.download_choose_quality then
        items[#items + 1] = {
            title = "Choose quality...", icon = "tune",
            value = { "script-message-to", self, "yt-dl-choose", url, title or "" },
        }
    end
    if opts.download_default_quality then
        items[#items + 1] = { title = "Default quality", hint = default_dl_format() or "", icon = "download",
                              value = run("video", default_dl_format()) }
    end
    if opts.download_audio then
        items[#items + 1] = { title = "Audio only", hint = tostring(opts.download_audio_format),
                              icon = "audiotrack", value = run("audio") }
    end
    if opts.download_subtitles then
        items[#items + 1] = { title = "Subtitles only", hint = tostring(opts.download_sub_lang),
                              icon = "subtitles", value = run("subs") }
    end
    if opts.download_embed_subs then
        items[#items + 1] = { title = "Video + subtitles", icon = "closed_caption",
                              value = run("embed", playing_format() or default_dl_format()) }
    end
    if opts.download_section then
        items[#items + 1] = { title = "Download a section...", icon = "content_cut",
                              value = { "script-message-to", self, "yt-dl-section", url, title or "" } }
    end
    return items
end

-- Opens a uosc menu on top of the grid: the grid steps aside and gets its keys back when the menu closes
local function open_followup_menu(menu)
    menu.on_close = { "script-message-to", mp.get_script_name(), "yt-ctx-closed", menu.type or "" }
    if state.active then
        mouse.menu_open = true
        unbind_grid_keys()
        draw_grid()
    end
    mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json(menu))
end

-- URL + title of the video that is playing
local function playing_url()
    local p = (mp.get_property("path") or ""):gsub("^ytdl://", "")
    if p:match("^https?://") then return p, mp.get_property("media-title") end
    if p:match("^[%w_-]+$") and #p == 11 then
        return "https://www.youtube.com/watch?v=" .. p, mp.get_property("media-title")
    end
    return nil
end

-- Right-click menu (uosc). Its actions come back as "yt-ctx" script messages (registered at the bottom).
local function open_context_menu(i)
    local e = state.results[i]
    if not e then return end
    if not opts.use_uosc then
        show_feedback("Right-click menu needs uosc (use_uosc = true)")
        return
    end

    local self = mp.get_script_name()
    local kind = classify(e)
    local function item(title, icon, action)
        return { title = title, icon = icon,
                 value = { "script-message-to", self, "yt-ctx", action } }
    end

    local items
    if kind == "video" then
        items = {
            item("Play", "play_arrow", "play"),
            item("Append to playlist", "playlist_add", "append"),
            item("Copy video link", "content_copy", "copy"),
        }
        if opts.download_menu then
            local url = entry_url(e)
            if url then
                items[#items + 1] = { title = "Download", icon = "download", items = download_items(url, e.title) }
            end
        else
            items[#items + 1] = item("Download video", "download", "download")
        end
    elseif kind == "channel" then
        items = {
            item("Open channel", "person", "open"),
            item("Copy channel link", "content_copy", "copy"),
        }
    else
        items = {
            item(kind == "mix" and "Open mix" or "Open playlist", "list", "open"),
            item("Append to playlist", "playlist_add", "append"),
            item("Copy link", "content_copy", "copy"),
        }
        if opts.download_playlist then
            local url = entry_url(e)
            if url then
                local self2 = mp.get_script_name()
                items[#items + 1] = { title = "Download whole playlist", icon = "download", items = {
                    { title = "Video", hint = default_dl_format() or "", icon = "download",
                      value = { "script-message-to", self2, "yt-dl-run", "playlist", url, e.title or "", default_dl_format() or "" } },
                    { title = "Audio only", hint = tostring(opts.download_audio_format), icon = "audiotrack",
                      value = { "script-message-to", self2, "yt-dl-run", "playlist_audio", url, e.title or "", "" } },
                } }
            end
        end
    end

    mouse.menu_open = true
    mouse.menu_idx, mouse.menu_entry = i, e
    unbind_grid_keys()   -- grid keys + mouse go quiet so the uosc menu gets them
    draw_grid()          -- grid steps aside: only the selected video (or nothing) stays visible

    -- Short fixed title on purpose: uosc sizes the menu to its longest line, and a long video title made it very wide
    mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json({
        type = "yt_context",
        title = ({ video = "Video", channel = "Channel", mix = "Mix", playlist = "Playlist" })[kind] or "Options",
        items = items,
        on_close = { "script-message-to", self, "yt-ctx-closed", "yt_context" },
    }))
end

local function click_cancel()
    if mouse.timer then mouse.timer:kill() end
    mouse.timer, mouse.timer_idx = nil, nil
end

-- ESC key and the close button: inside a channel list or playlist / mix opened from another
-- grid it steps back one grid first; otherwise it closes the grid.
local function grid_close_step()
    if current_load then cancel_load(); return end
    if not state.fetching and esc_goes_back() then
        go_back()
        return
    end
    back_stack = {}
    close_grid()
end

-- Ctrl+R / the refresh button: skip the saved list and fetch page 1 again
local function refresh_page()
    if not state.active or state.fetching then return end
    clear_cache()
    refreshing = true
    draw_grid()
    force_refresh = true
    fetch_and_render(state.mode, state.query, 1)
    force_refresh = false
end

local function left_click(is_dbl)
    if not state.active or mouse.menu_open then return end
    if state.fetching then
        -- only the close button works while a list is loading (it cancels the load)
        local mp0 = mp.get_property_native("mouse-pos")
        local b = nav_box.close
        if opts.page_buttons and mp0 and mp0.hover and b.x2 > 0 and current_load
           and mp0.x >= b.x1 and mp0.x <= b.x2 and mp0.y >= b.y1 and mp0.y <= b.y2 then
            grid_close_step()
        end
        return
    end
    local now = mp.get_time()
    if now < mouse.ignore_until then return end

    local mpos = mp.get_property_native("mouse-pos")
    if opts.page_buttons and mpos and mpos.hover then
        for which, b in pairs(nav_box) do
            if b.x2 > 0 and mpos.x >= b.x1 and mpos.x <= b.x2 and mpos.y >= b.y1 and mpos.y <= b.y2 then
                click_cancel()
                if which == "close" then
                    grid_close_step()
                elseif which == "refresh" then
                    refresh_page()
                elseif which == "prev" then
                    if state.page > 1 then fetch_and_render(state.mode, state.query, state.page - 1) end
                else
                    fetch_and_render(state.mode, state.query, state.page + 1)
                end
                return
            end
        end
    end

    local i = hovered_index()
    if not i then
        click_cancel()
        return
    end
    if state.cursor ~= i then
        state.cursor = i
        draw_grid()
    end

    -- second click on the same video: append it
    if is_dbl or (mouse.timer and mouse.timer_idx == i) then
        click_cancel()
        mouse.ignore_until = now + 0.25
        -- channels / playlists / mixes can't be appended: a double click just opens them
        execute_selection(classify(state.results[i]) == "video")
        return
    end

    -- first click: wait a moment to see whether a second one follows, then play
    click_cancel()
    local results = state.results
    local delay = (mp.get_property_number("input-doubleclick-time") or 300) / 1000
    mouse.timer_idx = i
    mouse.timer = mp.add_timeout(delay, function()
        mouse.timer, mouse.timer_idx = nil, nil
        if not state.active or state.results ~= results then return end
        state.cursor = i
        execute_selection(false)
    end)
end

local function right_click()
    if not state.active or state.fetching or mouse.menu_open then return end
    click_cancel()
    local i = hovered_index()
    if not i then return end
    if state.cursor ~= i then
        state.cursor = i
        draw_grid()
    end
    open_context_menu(i)
end

local function bind_mouse()
    mp.add_forced_key_binding("MBTN_LEFT", "grid-click", function() left_click(false) end)
    -- also swallows mpv's default "double click = fullscreen" while the grid is open
    mp.add_forced_key_binding("MBTN_LEFT_DBL", "grid-click-dbl", function() left_click(true) end)
    mp.add_forced_key_binding("MBTN_RIGHT", "grid-rclick", function() right_click() end)
end

local function bind_keys()
    bind_mouse()
    mp.add_forced_key_binding("UP", "grid-up", function() move_cursor(0, -1) end)
    mp.add_forced_key_binding("DOWN", "grid-down", function() move_cursor(0, 1) end)

       mp.add_forced_key_binding("LEFT", "grid-left", function()
        if state.cursor > 1 then
            state.cursor = state.cursor - 1
            draw_grid()
        elseif state.page > 1 and not state.fetching then
            -- first video on the page: go back a page, landing on its last video
            state.pending_cursor = "last"
            fetch_and_render(state.mode, state.query, state.page - 1)
        end
    end, { repeatable = true })

    mp.add_forced_key_binding("RIGHT", "grid-right", function()
        if state.cursor < #state.results then
            state.cursor = state.cursor + 1
            draw_grid()
        elseif state.page * opts.page_size < #state.raw_entries then
            -- last video on the page: go to the next page
            fetch_and_render(state.mode, state.query, state.page + 1)
        else
            show_feedback("Last page")
        end
    end, { repeatable = true })
    
    
    mp.add_forced_key_binding("ENTER", "grid-enter", function() execute_selection(false) end)
    mp.add_forced_key_binding("Shift+ENTER", "grid-append", function() execute_selection(true) end)
    mp.add_forced_key_binding("Ctrl+ENTER", "grid-playrest", play_from_here)
    mp.add_forced_key_binding("BS", "grid-back", go_back)
    mp.add_forced_key_binding("ESC", "grid-esc", grid_close_step)
    mp.add_forced_key_binding("Ctrl+c", "grid-copy", copy_selected_link)
    if opts.nav_menu_key and opts.use_uosc then
        mp.add_forced_key_binding("g", "grid-nav", function() open_nav_menu() end)
    end
    
    
    mp.add_forced_key_binding("Ctrl+r", "grid-refresh", refresh_page)
    
    
    

    mp.add_forced_key_binding("n", "grid-next", function()
        if not state.active then return end
        fetch_and_render(state.mode, state.query, state.page + 1)
    end)
    mp.add_forced_key_binding("p", "grid-prev", function()
        if not state.active then return end
        if state.page > 1 then
            fetch_and_render(state.mode, state.query, state.page - 1)
        end
    end)
end

--------------------------------------------------------------------------
-- Feed menu
--------------------------------------------------------------------------

local feed_menu = {
    active = false,
    index = 1,
    ass = mp.create_osd_overlay("ass-events"),
}

local function close_feed_menu()
    if not feed_menu.active then return end
    feed_menu.active = false
    feed_menu.ass:remove()
    mp.remove_key_binding("feed-menu-up")
    mp.remove_key_binding("feed-menu-down")
    mp.remove_key_binding("feed-menu-down-j")
    mp.remove_key_binding("feed-menu-up-k")
    mp.remove_key_binding("feed-menu-select")
    mp.remove_key_binding("feed-menu-esc")
end

local function render_feed_menu()
    if not feed_menu.active then return end

    local osd_w = mp.get_property_number("osd-width") or 1280
    local osd_h = mp.get_property_number("osd-height") or 720

    feed_menu.ass.res_x = osd_w
    feed_menu.ass.res_y = osd_h

    local box_w = 500
    local box_h = 40 + (#FEEDS * 40) + 60
    local box_x = math.floor((osd_w - box_w) / 2)
    local box_y = math.floor((osd_h - box_h) / 2)

    local ass = string.format(
        "{\\an7\\pos(%d,%d)}{\\1a&H00&\\1c&H101010&\\3a&H40&\\3c&H404040&\\bord1}{\\p1}" ..
        "m 0 0 l %d 0 l %d %d l 0 %d{\\p0}",
        box_x, box_y, box_w, box_w, box_h, box_h
    )

    ass = ass .. string.format(
        "{\\an7\\pos(%d,%d)}{\\fs32\\b1\\1a&H00&\\1c&HFFFFFF&}YouTube feeds{\\b0}\n",
        box_x + 20, box_y + 15
    )

    for i, feed in ipairs(FEEDS) do
        local marker = (i == feed_menu.index) and "▶ " or "  "
        local color = (i == feed_menu.index) and opts.c_feed_sel or "&HCCCCCC&"
        ass = ass .. string.format(
            "{\\an7\\pos(%d,%d)}{\\fs22\\1a&H00&\\1c&H%s&}%s%d  %s\n",
            box_x + 20,
            box_y + 55 + (i - 1) * 40,
            color,
            marker,
            i,
            feed.label
        )
    end

    ass = ass .. string.format(
        "{\\an7\\pos(%d,%d)}{\\fs16\\1a&H00&\\1c&H888888&}" ..
        "↑/↓ or j/k: select  Enter: open  Esc: close\n",
        box_x + 20,
        box_y + box_h - 35
    )

    feed_menu.ass.data = ass
    feed_menu.ass:update()
end

local function feed_menu_up()
    if not feed_menu.active then return end
    feed_menu.index = feed_menu.index - 1
    if feed_menu.index < 1 then
        feed_menu.index = #FEEDS
    end
    render_feed_menu()
end

local function feed_menu_down()
    if not feed_menu.active then return end
    feed_menu.index = feed_menu.index + 1
    if feed_menu.index > #FEEDS then
        feed_menu.index = 1
    end
    render_feed_menu()
end

local function show_cookies_not_ready_feedback()
    if cookies_ready then
        return
    end

    show_standalone_feedback(
        "Refreshing YouTube cookies...\nPlease wait.",
        4
    )
end

local function feed_menu_select()
    if not feed_menu.active then return end

    local feed = FEEDS[feed_menu.index]
    if not feed then return end

    if not cookies_ready then
        show_cookies_not_ready_feedback()
        return
    end

    close_feed_menu()

    clear_cache()
    cleanup_thumbnail_cache()
    resize_for_grid()

    fetch_and_render("feed", feed.key, 1)
end

local function open_feed_menu()
    if state.active then
        close_grid()
        return
    end

    feed_menu.active = true
    feed_menu.index = 1

    mp.add_forced_key_binding("UP", "feed-menu-up", feed_menu_up)
    mp.add_forced_key_binding("DOWN", "feed-menu-down", feed_menu_down)
    mp.add_forced_key_binding("j", "feed-menu-down-j", feed_menu_down)
    mp.add_forced_key_binding("k", "feed-menu-up-k", feed_menu_up)
    mp.add_forced_key_binding("ENTER", "feed-menu-select", feed_menu_select)
    mp.add_forced_key_binding("ESC", "feed-menu-esc", close_feed_menu)

    render_feed_menu()
end

--------------------------------------------------------------------------
-- Direct feed keys
--------------------------------------------------------------------------

local function open_feed_direct(feed_key)
    if state.active or feed_menu.active then
        return
    end

    if not cookies_ready then
        show_cookies_not_ready_feedback()
        return
    end

    clear_cache()
    cleanup_thumbnail_cache()
    resize_for_grid()
    fetch_and_render("feed", feed_key, 1)
end

local function register_direct_feed_keys()
    for _, feed in ipairs(FEEDS) do
        local key = direct_feed_keys[feed.key]   -- nil = no key, but still usable via script-binding in input.conf
        mp.add_key_binding(key, "feed-direct-" .. feed.key, function()
            open_feed_direct(feed.key)
        end)
    end
end


--------------------------------------------------------------------------
-- Related videos (watch-page scrape, uses cookies) (edited)
--------------------------------------------------------------------------

local function current_video_id()
    for _, prop in ipairs({ "path", "stream-open-filename", "filename" }) do
        local s = mp.get_property(prop) or ""
        local id = s:match("[?&]v=([%w_-]+)")
            or s:match("youtu%.be/([%w_-]+)")
            or s:match("/shorts/([%w_-]+)")
        if id and #id == 11 then return id end
    end
    return nil
end

local function dig(t, ...)
    for _, k in ipairs({ ... }) do
        if type(t) ~= "table" then return nil end
        t = t[k]
    end
    return t
end

-- Cut one balanced {...} object out of a big string (respects JSON strings)
local function extract_json_object(s, start)
    local depth, i = 0, start
    while true do
        local p = s:find('[{}"]', i)
        if not p then return nil end
        local c = s:sub(p, p)
        if c == '"' then
            local j = p + 1
            while true do
                local q = s:find('["\\]', j)
                if not q then return nil end
                if s:sub(q, q) == "\\" then
                    j = q + 2
                else
                    j = q + 1
                    break
                end
            end
            i = j
        elseif c == "{" then
            depth = depth + 1
            i = p + 1
        else
            depth = depth - 1
            if depth == 0 then return s:sub(start, p) end
            i = p + 1
        end
    end
end

local AGE_UNITS = {
    second = 1, sec = 1, s = 1, minute = 60, min = 60, hour = 3600, hr = 3600, h = 3600,
    day = 86400, d = 86400, week = 604800, wk = 604800, w = 604800,
    month = 2592000, mo = 2592000, year = 31557600, yr = 31557600, y = 31557600,
}

-- "10 hours ago" / "Streamed 3 days ago" / "yesterday" -> seconds (nil if not English / not a date)
local function parse_age_seconds(text)
    if type(text) ~= "string" then return nil end
    local t = text:lower()
    local n, unit = t:match("(%d+)%s*(%a+)%s+ago")
    if n then
        local mult = AGE_UNITS[unit] or AGE_UNITS[(unit:gsub("s$", ""))]
        if mult then return tonumber(n) * mult end
    end
    if t:find("yesterday", 1, true) then return 86400 end
    if t:find("just now", 1, true) or t:find("today", 1, true) then return 0 end
    return nil
end

-- "1.2M views" / "345K views" / "1,234,567 views" -> number (nil if not English / not a view count)
local function parse_view_count(text)
    if type(text) ~= "string" then return nil end
    -- YouTube often uses non-breaking / thin spaces ("1.2M views"): turn them into normal spaces
    local t = text:lower():gsub("\194\160", " "):gsub("\226\128[\137\138\175]", " ")
    if not t:find("view", 1, true) then return nil end
    if t:match("no%s+views") then return 0 end
    -- screen-reader text: "45 thousand views", "1.2 million views"
    local wnum, word = t:match("([%d,%.]+)%s+(%a+)%s+views?")
    local words = { thousand = 1e3, million = 1e6, billion = 1e9 }
    if wnum and words[word] then
        local wn = tonumber((wnum:gsub(",", "")))
        if wn then return math.floor(wn * words[word] + 0.5) end
    end
    local num, suffix = t:match("([%d,%.]+)%s*([kmb]?)%s*views?")
    if not num then return nil end
    local n = tonumber((num:gsub(",", "")))
    if not n then return nil end
    local mult = ({ k = 1e3, m = 1e6, b = 1e9 })[suffix] or 1
    return math.floor(n * mult + 0.5)
end

-- bare short count such as "45K" or "1.2M" (YouTube's new layout drops the word "views")
local function parse_short_count(text)
    if type(text) ~= "string" then return nil end
    local num, suffix = text:lower():match("^%s*([%d,%.]+)%s*([kmb]?)%s*$")
    local n = num and tonumber((num:gsub(",", "")))
    if not n then return nil end
    return math.floor(n * (({ k = 1e3, m = 1e6, b = 1e9 })[suffix] or 1) + 0.5)
end

local function add_related(out, seen, id, title, channel, dur_str, age_secs, views)
    if not id or #id ~= 11 or seen[id] then return end
    seen[id] = true
    table.insert(out, {
        id = id,
        title = title or "(no title)",
        channel = channel or "",
        dur_str = dur_str,
        timestamp = age_secs and (os.time() - age_secs) or nil,
        view_count = views,
    })
end

local DEBUG_VIEWS_LOGGED = false   -- log the raw metadata once if view counts can't be read

local function walk_related(node, out, seen, depth)
    if type(node) ~= "table" or depth > 40 then return end

    -- Older layout
    local vr = node.compactVideoRenderer
    if type(vr) == "table" and vr.videoId then
        local title = dig(vr, "title", "simpleText") or dig(vr, "title", "runs", 1, "text")
        local channel = dig(vr, "longBylineText", "runs", 1, "text")
            or dig(vr, "shortBylineText", "runs", 1, "text")
        local age_secs = parse_age_seconds(dig(vr, "publishedTimeText", "simpleText")
            or dig(vr, "publishedTimeText", "runs", 1, "text"))
        local views = parse_view_count(dig(vr, "viewCountText", "simpleText")
            or dig(vr, "viewCountText", "runs", 1, "text")
            or dig(vr, "shortViewCountText", "simpleText"))
        views = views or parse_view_count(dig(vr, "title", "accessibility", "accessibilityData", "label"))
        add_related(out, seen, vr.videoId, title, channel, dig(vr, "lengthText", "simpleText"), age_secs, views)
        return
    end

    -- Newer layout
    local lv = node.lockupViewModel
    if type(lv) == "table" and lv.contentId then
        if lv.contentType == "LOCKUP_CONTENT_TYPE_VIDEO" then
            local meta = dig(lv, "metadata", "lockupMetadataViewModel")
            local title = dig(meta, "title", "content")
            local channel = dig(meta, "metadata", "contentMetadataViewModel",
                "metadataRows", 1, "metadataParts", 1, "text", "content")

            local dur
            local overlays = dig(lv, "contentImage", "thumbnailViewModel", "overlays")
            if type(overlays) == "table" then
                for _, ov in ipairs(overlays) do
                    local badges = dig(ov, "thumbnailBottomOverlayViewModel", "badges")
                    if type(badges) == "table" then
                        for _, b in ipairs(badges) do
                            local txt = dig(b, "thumbnailBadgeViewModel", "text")
                            if txt then dur = txt break end
                        end
                    end
                    if dur then break end
                end
            end
            -- "10 hours ago" sits in one of the metadata rows, next to the view count
            local age_secs, views
            local rows = dig(meta, "metadata", "contentMetadataViewModel", "metadataRows")
            if type(rows) == "table" then
                for _, row in ipairs(rows) do
                    local parts = type(row) == "table" and row.metadataParts
                    if type(parts) == "table" then
                        for _, part in ipairs(parts) do
                            age_secs = age_secs or parse_age_seconds(dig(part, "text", "content"))
                            local pc = dig(part, "text", "content")
                            views = views or parse_view_count(part.accessibilityLabel)
                                or parse_view_count(pc)
                                or (dig(part, "leadingIcon", "name") == "PLAY_ARROW_OUTLINED" and parse_short_count(pc))
                                or nil
                        end
                    end
                end
            end
            -- fallback: the screen-reader label holds the whole line, e.g. "... 227K views 17 hours ago ..."
            views = views or parse_view_count(dig(lv, "rendererContext", "accessibilityContext", "label"))
            if not views and not DEBUG_VIEWS_LOGGED then
                DEBUG_VIEWS_LOGGED = true
                msg.warn("related: no view count found for " .. tostring(lv.contentId)
                    .. " - metadata rows: " .. tostring(utils.format_json(rows)))
                msg.warn("related: accessibility label: "
                    .. tostring(dig(lv, "rendererContext", "accessibilityContext", "label")))
            end
            add_related(out, seen, lv.contentId, title, channel, dur, age_secs, views)
        end
        return
    end

    if #node > 0 then
        for _, v in ipairs(node) do walk_related(v, out, seen, depth + 1) end
    else
        for _, v in pairs(node) do walk_related(v, out, seen, depth + 1) end
    end
end




-- Token that loads "more" items at the end of a list (not the chip tokens)
local CONT_ITEM_PATTERN = '"continuationItemRenderer":%s*{.-"token":%s*"([^"]+)"'

local function find_token(node, depth)
    if type(node) ~= "table" or depth > 12 then return nil end
    local cc = node.continuationCommand
    if type(cc) == "table" and cc.token then return cc.token end
    for _, v in pairs(node) do
        local t = find_token(v, depth + 1)
        if t then return t end
    end
    return nil
end

-- Which chip each related source uses (label is compared in lower case)
local CHIP_MATCH = {
    tab     = { name = "Related",           fn = function(l) return l == "related" end },
    search  = { name = "From your search",  fn = function(l) return l == "from your search" end },
    foryou  = { name = "For you",           fn = function(l) return l == "for you" end },
    channel = { name = "From channel",      fn = function(l) return l:match("^from ") ~= nil and l ~= "from your search" end },
    recent  = { name = "Recently uploaded", fn = function(l) return l == "recently uploaded" end },
}

-- Returns the continuation token of the chip chosen by `want` (a CHIP_MATCH entry), or nil if absent
local function find_related_chip(node, want, depth)
    depth = depth or 0
    want = want or CHIP_MATCH.tab
    if type(node) ~= "table" or depth > 40 then return nil end

    local chip = node.chipCloudChipRenderer or node.chipViewModel
    if type(chip) == "table" then
        local label = dig(chip, "text", "simpleText")
            or dig(chip, "text", "content")
            or dig(chip, "text", "runs", 1, "text")
            or (type(chip.text) == "string" and chip.text)
        if label and want.fn(label:lower()) then
            return find_token(chip, 0)
        end
        return nil
    end

    for _, v in pairs(node) do
        local t = find_related_chip(v, want, depth + 1)
        if t then return t end
    end
    return nil
end

local function post_next(token, client_version, callback)
    local body = utils.format_json({
        context = { client = { clientName = "WEB", clientVersion = client_version, hl = "en" } },
        continuation = token,
    })
    local args = {
        "curl", "-s", "-L", "--compressed", "-X", "POST",
        "-A", "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:128.0) Gecko/20100101 Firefox/128.0",
        "-H", "Content-Type: application/json",
        "-H", "Origin: https://www.youtube.com",
    }
    if temp_cookie_file then
        table.insert(args, "-b")
        table.insert(args, temp_cookie_file)
    end
    table.insert(args, "--data")
    table.insert(args, body)
    table.insert(args, "https://www.youtube.com/youtubei/v1/next?prettyPrint=false")

    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        args = args,
        capture_stdout = true,
        capture_stderr = true,
    }, function(success, res)
        if not success or not res or res.status ~= 0 or not res.stdout or res.stdout == "" then
            callback(nil)
        else
            callback(res.stdout)
        end
    end)
end



local yt_client_version = nil   -- remembered from the watch page, reused by the view-count lookups

local RELATED_EXTRA_PAGES = 2   -- each extra page is roughly 15-20 more videos

local TOKEN_PATTERN = '"continuationCommand":%s*{%s*"token":%s*"([^"]+)"'

local function fetch_more(token, client_version, out, seen, pages_left, done, target)
    if not token or pages_left <= 0 or (target and #out >= target) then
        done()
        return
    end

    local body = utils.format_json({
        context = { client = { clientName = "WEB", clientVersion = client_version, hl = "en" } },
        continuation = token,
    })

    local args = {
        "curl", "-s", "-L", "--compressed",
        "-X", "POST",
        "-A", "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:128.0) Gecko/20100101 Firefox/128.0",
        "-H", "Content-Type: application/json",
        "-H", "Origin: https://www.youtube.com",
    }
    if temp_cookie_file then
        table.insert(args, "-b")
        table.insert(args, temp_cookie_file)
    end
    table.insert(args, "--data")
    table.insert(args, body)
    table.insert(args, "https://www.youtube.com/youtubei/v1/next?prettyPrint=false")

    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        args = args,
        capture_stdout = true,
        capture_stderr = true,
    }, function(success, res)
        if not success or not res or res.status ~= 0 or not res.stdout or res.stdout == "" then
            msg.warn("related: continuation request failed")
            done()
            return
        end

        local ok, data = pcall(utils.parse_json, res.stdout)
        if ok and type(data) == "table" then
            walk_related(data, out, seen, 0)
        else
            msg.warn("related: continuation parse failed")
            done()
            return
        end

        if target and #out >= target then done(); return end
        local next_token = res.stdout:match(CONT_ITEM_PATTERN)
        fetch_more(next_token, client_version, out, seen, pages_left - 1, done, target)
    end)
end



local function fetch_related(vid, source, callback)
    local args = {
        "curl", "-s", "-L", "--compressed",
        "-A", "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:128.0) Gecko/20100101 Firefox/128.0",
        "-H", "Accept-Language: en-US,en;q=0.9",
    }
    if temp_cookie_file then
        table.insert(args, "-b")
        table.insert(args, temp_cookie_file)
    end
    table.insert(args, "https://www.youtube.com/watch?v=" .. vid)

    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        args = args,
        capture_stdout = true,
        capture_stderr = true,
    }, function(success, res)
        if not success or not res or res.status ~= 0 or not res.stdout or res.stdout == "" then
            msg.error("related: curl failed: " .. tostring(res and res.status)
                .. " " .. tostring(res and res.stderr))
            callback(nil, "Request failed (is curl in PATH?)")
            return
        end

        local html = res.stdout
        local k = html:find('"secondaryResults":{', 1, true)
        if not k then
            if html:find("consent.youtube.com", 1, true) then
                callback(nil, "YouTube consent page (cookies not accepted)")
            else
                callback(nil, "No related-video data in page")
            end
            return
        end

        local chunk = extract_json_object(html, html:find("{", k, true))
        if not chunk then
            callback(nil, "Could not extract related data")
            return
        end

        local ok, data = pcall(utils.parse_json, chunk)
        if not ok or type(data) ~= "table" then
            msg.error("related: parse_json failed on " .. #chunk .. " bytes")
            callback(nil, "JSON parse failed")
            return
        end

        local out, seen = {}, { [vid] = true }
        walk_related(data, out, seen, 0)

        -- how many results this option should end up with (opts.related_count_*)
        local want_n = math.max(8, math.floor(tonumber(opts["related_count_" .. (source == "tab" and "tab" or source or "all")]) or 60))
        local MAX_PAGES = 25
        local raw_callback = callback
        callback = function(list, err)
            if list and #list > want_n then
                for i = #list, want_n + 1, -1 do list[i] = nil end
            end
            raw_callback(list, err)
        end

                        local version = html:match('"INNERTUBE_CONTEXT_CLIENT_VERSION":"([^"]+)"')
            or "2.20250101.00.00"
        yt_client_version = version

        local MIN_RESULTS = 60     -- target size when topping up from "All"
        local TAB_TOPUP = false    -- true = fill a short Related-tab list from All
        local TAB_EXTRA_PAGES = 5  -- extra batches to follow on the Related tab

        local all_token = chunk:match(CONT_ITEM_PATTERN)

        local function top_up(list)
            local have = { [vid] = true }
            for _, e in ipairs(list) do have[e.id] = true end
            for _, e in ipairs(out) do
                if #list >= MIN_RESULTS then break end
                if not have[e.id] then
                    table.insert(list, e)
                    have[e.id] = true
                end
            end
            msg.info("related: topped up to " .. #list .. " videos with All results")
        end

        local function finish(list, token, topup, pages)
            local function done()
                if topup and #list < MIN_RESULTS then
                    if all_token then
                        local s = { [vid] = true }
                        for _, e in ipairs(out) do s[e.id] = true end
                        fetch_more(all_token, version, out, s, RELATED_EXTRA_PAGES, function()
                            top_up(list)
                            callback(list, nil)
                        end)
                        return
                    end
                    top_up(list)
                end
                msg.info("related: final list has " .. #list .. " videos")
                callback(list, nil)
            end

            if token then
                local s = { [vid] = true }
                for _, e in ipairs(list) do s[e.id] = true end
                fetch_more(token, version, list, s, MAX_PAGES, done, want_n)
            else
                done()
            end
        end

        -- Option 1: All tab only
        if source == nil or source == "all" then
            msg.info("related: using All tab (" .. #out .. " videos in first batch)")
            finish(out, all_token, false)
            return
        end

        -- Option 2: a chip (Related / From your search / From channel / Recently uploaded / For you)
        local want = CHIP_MATCH[source] or CHIP_MATCH.tab
        local chip_token = find_related_chip(data, want)

        if not chip_token then
            if source == "tab" then   -- old behaviour: Related falls back to All
                msg.info("related: no 'Related' chip found, using All (" .. #out .. " videos)")
                finish(out, all_token, false)
            else
                msg.warn("related: no '" .. want.name .. "' chip on this video")
                callback(nil, "This video has no '" .. want.name .. "' chip")
            end
            return
        end

        post_next(chip_token, version, function(body)
            local rel, rseen = {}, { [vid] = true }
            local rtoken = nil
            if body then
                local ok2, rdata = pcall(utils.parse_json, body)
                if ok2 and type(rdata) == "table" then
                    walk_related(rdata, rel, rseen, 0)
                end
                rtoken = body:match(CONT_ITEM_PATTERN)
            end

            if #rel > 0 then
                msg.info("related: using 'Related' tab (" .. #rel .. " videos)")
                finish(rel, rtoken, TAB_TOPUP, TAB_EXTRA_PAGES)
            else
                if source == "tab" then
                    msg.warn("related: 'Related' tab request gave nothing, falling back to All")
                    finish(out, all_token, false)
                else
                    msg.warn("related: '" .. want.name .. "' chip request gave nothing")
                    callback(nil, "'" .. want.name .. "' list came back empty")
                end
            end
        end)
    end)
end


--------------------------------------------------------------------------
-- Main fetch_and_render
--------------------------------------------------------------------------



-- View counts for feeds that don't carry them (Home, Subscriptions, History, Watch Later,
-- playlists, channels, search): after a page is drawn, the videos on it that have no count
-- are looked up one by one (small YouTube requests) and the grid is redrawn as they arrive.
local enrich_views
do
local view_store_path = disk_cache_dir .. "/views.json"
local view_store = {}          -- id -> { n = views, t = time looked up }
local VIEW_TTL = 24 * 3600
do
    local f = io.open(view_store_path, "rb")
    if f then
        local raw = f:read("*a"); f:close()
        local ok, data = pcall(utils.parse_json, raw)
        if ok and type(data) == "table" then view_store = data end
    end
end

local view_save_timer, view_redraw_timer = nil, nil
local function save_view_store()
    if view_save_timer then return end
    view_save_timer = mp.add_timeout(2, function()
        view_save_timer = nil
        local now, keep, n = os.time(), {}, 0
        for id, v in pairs(view_store) do
            if type(v) == "table" and now - (v.t or 0) < VIEW_TTL and n < 3000 then keep[id] = v; n = n + 1 end
        end
        view_store = keep
        local f = io.open(view_store_path, "wb")
        if f then f:write(utils.format_json(keep)); f:close() end
    end)
end

local function redraw_views_soon()
    if view_redraw_timer then return end
    view_redraw_timer = mp.add_timeout(0.2, function()
        view_redraw_timer = nil
        if state.active and not mouse.menu_open then draw_grid() end
    end)
end

local views_warned = false
function enrich_views(entries)
    local todo, applied = {}, false
    for _, e in ipairs(entries or {}) do
        -- a count of 0 on a video older than an hour is usually the feed failing to read it, not a real 0
        local missing = not e.view_count
            or (e.view_count == 0 and (not e.timestamp or os.time() - e.timestamp > 3600))
        if e.id and missing and not e.views_tried and classify(e) == "video" then
            local c = view_store[e.id]
            if type(c) == "table" and os.time() - (c.t or 0) < VIEW_TTL then
                e.view_count, applied = c.n, true
            else
                e.views_tried = true
                todo[#todo + 1] = e
            end
        end
    end
    if applied then redraw_views_soon() end

    local api_key = tostring(opts.youtube_api_key or ""):gsub("%s", "")
    if #todo > 0 and api_key ~= "" then
        -- one request for the whole page (YouTube Data API v3, up to 50 ids)
        local by_id, ids = {}, {}
        for _, e in ipairs(todo) do
            if not by_id[e.id] then by_id[e.id] = {}; ids[#ids + 1] = e.id end
            table.insert(by_id[e.id], e)
        end
        local url = "https://www.googleapis.com/youtube/v3/videos?part=statistics&fields=items(id,statistics(viewCount))&id="
            .. table.concat(ids, ",") .. "&key=" .. api_key
        mp.command_native_async({
            name = "subprocess", playback_only = false,
            args = { "curl", "-s", "-L", "--compressed", url },
            capture_stdout = true, capture_stderr = true,
        }, function(success, res)
            local ok, data = pcall(utils.parse_json, success and res and res.stdout or "")
            if not ok or type(data) ~= "table" or type(data.items) ~= "table" then
                msg.warn("views: API request failed: " .. tostring(res and res.stdout):sub(1, 300))
                return
            end
            if data.error then
                msg.warn("views: API error: " .. tostring(data.error.message))
                return
            end
            for _, it in ipairs(data.items) do
                local n = tonumber(it.statistics and it.statistics.viewCount)
                if n and by_id[it.id] then
                    for _, e in ipairs(by_id[it.id]) do e.view_count = n end
                    view_store[it.id] = { n = n, t = os.time() }
                end
            end
            save_view_store()
            redraw_views_soon()
        end)
        return
    end
    if not opts.views_fallback_single then return end

    for _, e in ipairs(todo) do
        local body = utils.format_json({
            context = { client = { clientName = "WEB", clientVersion = yt_client_version or "2.20250101.00.00", hl = "en" } },
            videoId = e.id,
        })
        local args = {
            "curl", "-s", "-L", "--compressed", "-X", "POST",
            "-A", "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:128.0) Gecko/20100101 Firefox/128.0",
            "-H", "Content-Type: application/json",
            "-H", "Origin: https://www.youtube.com",
        }
        if temp_cookie_file then
            args[#args + 1] = "-b"
            args[#args + 1] = temp_cookie_file
        end
        args[#args + 1] = "--data"
        args[#args + 1] = body
        args[#args + 1] = "https://www.youtube.com/youtubei/v1/next?prettyPrint=false"

        mp.command_native_async({
            name = "subprocess", playback_only = false, args = args,
            capture_stdout = true, capture_stderr = true,
        }, function(success, res)
            local out = success and res and res.status == 0 and res.stdout or ""
            local n = tonumber(out:match('"originalViewCount":"(%d+)"'))
            if not n then
                n = parse_view_count(out:match('"videoViewCountRenderer":{"viewCount":{"simpleText":"([^"]-)"'))
            end
            if n then
                e.view_count = n
                view_store[e.id] = { n = n, t = os.time() }
                save_view_store()
                redraw_views_soon()
            elseif not views_warned then
                views_warned = true
                msg.warn("views: could not read a view count for " .. tostring(e.id)
                    .. " (response " .. #out .. " bytes)")
            end
        end)
    end
end
end

local function url_encode(s)
    return (s:gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end))
end



function fetch_and_render(mode, query, page)
    if state.fetching then return end

    -- a brand-new search or feed (not a refresh, not "back") starts a fresh trail
    if (mode == "search" or mode == "feed") and page == 1 and not force_refresh and not going_back then
        back_stack = {}
    end

    local cache_key = mode .. ":" .. tostring(query)

    -- Refresh (Ctrl+R / the refresh button): the grid stays on screen from start to finish and only the
    -- "Refreshing... wait a moment" line on the title row shows (no wiping, no big message in the middle).
    -- A refresh that fails just leaves the old grid and says so.
    local keep_grid = refreshing and state.active
    local function keep_grid_failed(text)
        if not keep_grid or not state.active then return false end
        state.fetching, refreshing = false, false
        show_feedback(text, 4)
        return true
    end

    local function render_page_from_entries(all_entries)
        do
            local vids, with_views = 0, 0
            for _, e in ipairs(all_entries) do
                if classify(e) == "video" then
                    vids = vids + 1
                    if e.view_count then with_views = with_views + 1 end
                end
            end
            msg.info(string.format("YT-Search: view_count present on %d/%d videos (%s)",
                with_views, vids, mode .. ":" .. tostring(query)))
        end
    
        if mode == "search" and opts.search_results_uosc and open_uosc_results then
            open_uosc_results(all_entries, query)
            return
        end
        state.raw_entries = all_entries
        local start_idx = (page - 1) * opts.page_size + 1
        local end_idx = math.min(page * opts.page_size, #all_entries)

        local page_results = {}
        for i = start_idx, end_idx do
            table.insert(page_results, all_entries[i])
        end

        state.results = page_results
        state.mode = mode
        state.query = query
        state.page = page
        state.cursor = 1

                if state.pending_cursor == "last" then
            state.cursor = math.max(1, #page_results)
        end
        
        if state.restore_cursor then
            state.cursor = math.max(1, math.min(state.restore_cursor, #page_results))
            state.restore_cursor = nil
        end

        state.pending_cursor = nil
        state.active = true
        hide_uosc_elements()

        clear_overlays()
        bind_keys()
        draw_grid()

    for _, e in ipairs(state.results) do
            if e.id then
                local ekind = classify(e)
                if not e.thumb_url and ekind ~= "video" and ekind ~= "channel" and not e.thumb_tried then
                    e.thumb_tried = true
                    resolve_first_video(e, function()
                        if state.active and state.page == page then fetch_thumbnail(e.id, page, e.thumb_url) end
                    end)
                else
                    fetch_thumbnail(e.id, page, e.thumb_url)
                end
            end
        end

        enrich_views(state.results)   -- add view counts the feed did not provide
    end

    -- Feed mode: all feeds via yt-dlp + cookies
    if mode == "feed" then
        local feed_def = nil
        for _, f in ipairs(FEEDS) do
            if f.key == query then
                feed_def = f
                break
            end
        end

        if not feed_def then
            msg.error("YT-Search: Unknown feed key: " .. tostring(query))
            show_feedback("Unknown feed: " .. tostring(query))
            return
        end


        if feed_def.related then
            if page_cache[cache_key] then
                local cached = page_cache[cache_key]
                if (page - 1) * opts.page_size + 1 <= #cached then
                    render_page_from_entries(cached)
                else
                    state.page = math.max(1, page - 1)
                    show_feedback("No more related videos")
                end
                return
            end

            local vid = current_video_id()
            if not vid then
                restore_window()
                show_standalone_feedback("Related videos: current file is not a YouTube video", 3)
                return
            end
            
            
            
            if not force_refresh then
                local cached, age = disk_cache_load(feed_def.key, vid)
                if cached then
                    page_cache[cache_key] = cached
                    render_page_from_entries(cached)
                    show_feedback(string.format("Cached %d min ago - Ctrl+R to refresh", math.floor(age / 60)))
                    return
                end
            end
            
            

            state.fetching = true
            if not keep_grid then clear_overlays() end

            local osd_w = mp.get_property_number("osd-width") or 1280
            local osd_h = mp.get_property_number("osd-height") or 720
            if not keep_grid then
                ov_ass.res_x, ov_ass.res_y = osd_w, osd_h
                ov_ass.data = string.format(
                    "{\\an5}{\\pos(%d,%d)}{\\fs50\\b1}%s{\\b0}",
                    math.floor(osd_w / 2), math.floor(osd_h / 2),
                    refreshing and "Refreshing... wait a moment" or "Fetching related videos..."
                )
                ov_ass:update()
            end

                fetch_related(vid, feed_def.related, function(entries, err)
                state.fetching = false
                refreshing = false
                if not entries or #entries == 0 then
                    if keep_grid_failed("Related: " .. (err or "no results")) then return end
                    ov_ass.data = string.format(
                        "{\\an5}{\\pos(%d,%d)}{\\fs36\\1c&000000&\\3c" .. opts.c_error .. "\\bord3}Related: %s",
                        math.floor(osd_w / 2), math.floor(osd_h / 2), escape_ass(err or "no results")
                    )
                    ov_ass:update()
                    restore_window()
                    clear_ov_later(4)
                    return
                end
                page_cache[cache_key] = entries
                disk_cache_save(feed_def.key, vid, entries)
                render_page_from_entries(entries)
            end)
            return
        end


        local feed_url = get_feed_url(feed_def.key)
        if not feed_url then
            msg.error("YT-Search: No URL mapped for feed key: " .. tostring(feed_def.key))
            show_feedback("No URL for feed: " .. tostring(feed_def.key))
            return
        end

        if page_cache[cache_key] then
            local start_idx = (page - 1) * opts.page_size + 1
            if start_idx <= #page_cache[cache_key] then
                render_page_from_entries(page_cache[cache_key])
                state.fetching = false
                return
            end
            state.fetching = false
            show_feedback("No more items in this feed")
            return
        end
        
        
        
        
        if not force_refresh then
            local cached, age = disk_cache_load(feed_def.key, nil)
            if cached then
                page_cache[cache_key] = cached
                render_page_from_entries(cached)
                show_feedback(string.format("Cached %d min ago - Ctrl+R to refresh", math.floor(age / 60)))
                return
            end
        end
        
        

        state.fetching = true
        if not keep_grid then clear_overlays() end

        local osd_w = mp.get_property_number("osd-width") or 1280
        local osd_h = mp.get_property_number("osd-height") or 720
        if not keep_grid then
            ov_ass.res_x, ov_ass.res_y = osd_w, osd_h

            ov_ass.data = string.format(
                "{\\an5}{\\pos(%d,%d)}{\\fs50\\b1}%s{\\b0}",
                math.floor(osd_w / 2), math.floor(osd_h / 2),
                refreshing and "Refreshing... wait a moment" or ("Fetching Feed: " .. feed_def.label)
            )
            ov_ass:update()
        end

        local args = {
            opts.yt_dlp_path,
            "--no-warnings",
            "-J",
            "--flat-playlist",
            "--extractor-args", "youtube:flat-playlist=true",
            "--extractor-args", "youtubetab:approximate_date",
            "--playlist-end", tostring(math.max(8, math.floor(tonumber(opts["feed_count_" .. feed_def.key]) or (opts.page_size * 6)))),
            feed_url,
        }

        if temp_cookie_file then
            table.insert(args, 3, "--cookies")
            table.insert(args, 4, temp_cookie_file)
        end

        mp.command_native_async({
            name = "subprocess",
            playback_only = false,
            args = args,
            capture_stdout = true,
            capture_stderr = true,
        }, function(success, res, err)
            state.fetching = false
            refreshing = false

            if not success or not res or res.status ~= 0 or not res.stdout or res.stdout == "" then
                msg.error("yt-dlp feed failed: status=" .. tostring(res and res.status)
                    .. " stderr=" .. tostring(res and res.stderr))
                if keep_grid_failed("Refresh failed - check console") then return end
                ov_ass.data = string.format(
                    "{\\an5}{\\pos(%d,%d)}{\\fs40\\1c&000000&\\3c" .. opts.c_error .. "\\bord3}Feed Failed. Check console.",
                    math.floor(osd_w / 2), math.floor(osd_h / 2)
                )
                ov_ass:update()
                restore_window()
                clear_ov_later(4)
                return
            end

            local ok, data = pcall(utils.parse_json, res.stdout)
            local entries = (ok and data and data.entries) or {}
            entries = filter_entries(entries)
            
            if #entries == 0 then
                if keep_grid_failed("Refresh: feed is empty") then return end
                ov_ass.data = string.format(
                    "{\\an5}{\\pos(%d,%d)}{\\fs40\\1c&000000&\\3c" .. opts.c_error .. "\\bord3}Feed empty: %s",
                    math.floor(osd_w / 2), math.floor(osd_h / 2), feed_def.label
                )
                ov_ass:update()
                restore_window()
                clear_ov_later(4)
                return
            end

            page_cache[cache_key] = entries
            disk_cache_save(feed_def.key, nil, entries)
            state.continuation = nil
            render_page_from_entries(entries)
        end)

        return
    end

    -- Playlist / mix mode: every video inside a playlist or mix, shown in the grid
    if mode == "playlist" then
        local pkind, plist_url, pname = tostring(query):match("^(%w+)|([^|]*)|(.*)$")
        if not pkind or plist_url == "" then
            msg.error("YT-Search: bad playlist request: " .. tostring(query))
            return
        end

        if page_cache[cache_key] then
            local cached = page_cache[cache_key]
            if (page - 1) * opts.page_size + 1 <= #cached then
                render_page_from_entries(cached)
            else
                show_feedback("No more videos")
            end
            return
        end

        local count = math.max(1, math.floor(tonumber(opts.playlist_video_count) or 100))
        local was_active = state.active

        -- saved copy on disk (the count is part of the id, so changing playlist_video_count refetches)
        local plist_disk_id = search_cache_id(tostring(query) .. "|" .. count)
        if not force_refresh then
            local cached, age = disk_cache_load("playlist", plist_disk_id)
            if cached then
                page_cache[cache_key] = cached
                render_page_from_entries(cached)
                show_feedback(string.format("Cached %d min ago - Ctrl+R to refresh", math.floor(age / 60)))
                return
            end
        end

        state.fetching = true
        if not keep_grid then clear_overlays() end
        local osd_w = mp.get_property_number("osd-width") or 1280
        local osd_h = mp.get_property_number("osd-height") or 720
        if not keep_grid then
            ov_ass.res_x, ov_ass.res_y = osd_w, osd_h
            ov_ass.data = string.format(
                "{\\an5}{\\pos(%d,%d)}{\\fs50\\b1}%s{\\b0}",
                math.floor(osd_w / 2), math.floor(osd_h / 2),
                refreshing and "Refreshing... wait a moment" or escape_ass("Fetching: " .. pname)
            )
            ov_ass:update()
        end

        local job = start_load_job()
        local args = { opts.yt_dlp_path, "--no-warnings", "-J", "--flat-playlist",
                       "--extractor-args", "youtubetab:approximate_date",
                       "--playlist-end", tostring(count), plist_url }
        if temp_cookie_file then
            table.insert(args, 3, "--cookies")
            table.insert(args, 4, temp_cookie_file)
        end

        job.handle = mp.command_native_async({
            name = "subprocess",
            playback_only = false,
            args = args,
            capture_stdout = true,
            capture_stderr = true,
        }, function(success, res)
            -- ESC cancelled this load: the previous grid is already back
            if job.cancelled then return end
            finish_load_job(job)
            -- the grid was closed some other way while loading: don't pop it back open
            if was_active and not state.active then
                state.fetching = false
                refreshing = false
                return
            end

            local videos, seen = {}, {}
            if success and res and res.status == 0 and res.stdout and res.stdout ~= "" then
                local ok, data = pcall(utils.parse_json, res.stdout)
                if ok and type(data) == "table" and type(data.entries) == "table" then
                    for _, e in ipairs(filter_entries(data.entries)) do
                        local t = (e.title or ""):lower()
                        local gone = t:find("^%[private video%]") or t:find("^%[deleted video%]")
                            or t:find("^%[unavailable video%]")
                        if classify(e) == "video" and not gone and not seen[e.id] then
                            seen[e.id] = true
                            table.insert(videos, e)
                        end
                    end
                end
            else
                msg.warn("YT-Search: playlist request failed: " .. tostring(res and res.stderr))
            end

            if #videos > 0 then
                state.fetching = false
                refreshing = false
                page_cache[cache_key] = videos
                disk_cache_save("playlist", plist_disk_id, videos)
                render_page_from_entries(videos)
            else
                state.fetching = false
                refreshing = false
                msg.error("YT-Search: no videos found in " .. tostring(plist_url))
                if keep_grid_failed("Refresh failed - check console") then return end
                if was_active and #back_stack > 0 then
                    -- put the grid you came from back, and say what happened
                    local prev = table.remove(back_stack)
                    going_back = true
                    state.restore_cursor = prev.cursor
                    fetch_and_render(prev.mode, prev.query, prev.page)
                    going_back = false
                    show_feedback("Couldn't load that playlist (see console)")
                else
                    ov_ass.data = string.format(
                        "{\\an5}{\\pos(%d,%d)}{\\fs40\\1c&000000&\\3c" .. opts.c_error .. "\\bord3}Playlist failed. Check console.",
                        math.floor(osd_w / 2), math.floor(osd_h / 2)
                    )
                    ov_ass:update()
                    restore_window()
                    clear_ov_later(4)
                end
            end
        end)
        return
    end

    -- Channel mode: a channel's Latest / Most popular videos (picked in the channel menu)
    if mode == "channel" then
        local sort, chan_url, chan_id, chan_name = tostring(query):match("^(%w+)|([^|]*)|([^|]*)|(.*)$")
        if not sort or chan_url == "" then
            msg.error("YT-Search: bad channel request: " .. tostring(query))
            return
        end

        if page_cache[cache_key] then
            local cached = page_cache[cache_key]
            if (page - 1) * opts.page_size + 1 <= #cached then
                render_page_from_entries(cached)
            else
                show_feedback("No more videos")
            end
            return
        end

        local count = math.max(1, math.floor(tonumber(opts.channel_video_count) or 30))

        -- saved copy on disk (the count is part of the id, so changing channel_video_count refetches)
        local chan_disk_id = search_cache_id(tostring(query) .. "|" .. count)
        if not force_refresh then
            local cached, age = disk_cache_load("channel", chan_disk_id)
            if cached then
                page_cache[cache_key] = cached
                render_page_from_entries(cached)
                show_feedback(string.format("Cached %d min ago - Ctrl+R to refresh", math.floor(age / 60)))
                return
            end
        end

        local candidates = {}
        if sort == "popular" then
            -- the channel's "popular uploads" playlist first (explicit order), sort=p page as fallback
            if chan_id ~= "" then
                table.insert(candidates, "https://www.youtube.com/playlist?list=UULP" .. chan_id:sub(3))
            end
            table.insert(candidates, chan_url .. "/videos?view=0&sort=p&flow=grid")
        else
            table.insert(candidates, chan_url .. "/videos")
        end

        state.fetching = true
        if not keep_grid then clear_overlays() end
        local osd_w = mp.get_property_number("osd-width") or 1280
        local osd_h = mp.get_property_number("osd-height") or 720
        if not keep_grid then
            ov_ass.res_x, ov_ass.res_y = osd_w, osd_h
            ov_ass.data = string.format(
                "{\\an5}{\\pos(%d,%d)}{\\fs50\\b1}%s{\\b0}",
                math.floor(osd_w / 2), math.floor(osd_h / 2),
                refreshing and "Refreshing... wait a moment" or escape_ass("Fetching " .. chan_name .. ": " .. (sort == "popular" and "Popular videos" or "Latest videos"))
            )
            ov_ass:update()
        end

        local job = start_load_job()

        local function fail(why)
            finish_load_job(job)
            state.fetching = false
            refreshing = false
            msg.error("YT-Search: channel fetch failed: " .. tostring(why))
            if keep_grid_failed("Refresh failed - check console") then return end
            ov_ass.data = string.format(
                "{\\an5}{\\pos(%d,%d)}{\\fs40\\1c&000000&\\3c" .. opts.c_error .. "\\bord3}Channel failed. Check console.",
                math.floor(osd_w / 2), math.floor(osd_h / 2)
            )
            ov_ass:update()
            restore_window()
            clear_ov_later(4)
        end

        local function try(i)
            local args = { opts.yt_dlp_path, "--no-warnings", "-J", "--flat-playlist",
                           "--extractor-args", "youtubetab:approximate_date",
                           "--playlist-end", tostring(count), candidates[i] }
            if temp_cookie_file then
                table.insert(args, 3, "--cookies")
                table.insert(args, 4, temp_cookie_file)
            end
            job.handle = mp.command_native_async({
                name = "subprocess",
                playback_only = false,
                args = args,
                capture_stdout = true,
                capture_stderr = true,
            }, function(success, res)
                -- ESC cancelled this load: the previous grid is already back
                if job.cancelled then return end
                local entries = {}
                if success and res and res.status == 0 and res.stdout and res.stdout ~= "" then
                    local ok, data = pcall(utils.parse_json, res.stdout)
                    if ok and type(data) == "table" and type(data.entries) == "table" then
                        local who = (chan_name ~= "" and chan_name) or data.channel or data.uploader or ""
                        for _, e in ipairs(data.entries) do
                            e.channel = e.channel or e.uploader or who
                            table.insert(entries, e)
                        end
                        entries = filter_entries(entries)
                    end
                else
                    msg.warn("YT-Search: channel request failed: " .. tostring(res and res.stderr))
                end

                if #entries > 0 then
                    finish_load_job(job)
                    state.fetching = false
                    refreshing = false
                    page_cache[cache_key] = entries
                    disk_cache_save("channel", chan_disk_id, entries)
                    render_page_from_entries(entries)
                elseif i < #candidates then
                    msg.warn("YT-Search: no videos from that source, trying the fallback")
                    try(i + 1)
                else
                    fail(res and res.stderr or "no videos found")
                end
            end)
        end
        try(1)
        return
    end

    -- Search mode (yt-dlp)
    
    
    
    
    local search_id = search_cache_id(query .. "|" .. tostring(opts.keep_playlists) .. tostring(opts.keep_mixes) .. tostring(opts.keep_channels))

    -- N/P paging: reuse the list already in memory
    if page_cache[cache_key] then
        local cached = page_cache[cache_key]
        if (page - 1) * opts.page_size + 1 <= #cached then
            render_page_from_entries(cached)
        else
            state.page = math.max(1, page - 1)
            show_feedback("No more results")
        end
        return
    end

    -- Same search as before (any mpv instance): load from disk
    if not force_refresh then
        local cached, age = disk_cache_load("search", search_id)
        if cached then
            page_cache[cache_key] = cached
            render_page_from_entries(cached)
            show_feedback(string.format("Cached %d min ago - Ctrl+R to refresh", math.floor(age / 60)))
            return
        end
    end
    
    
    
    
    local want = opts.search_count
    local args
    if opts.keep_playlists or opts.keep_mixes or opts.keep_channels then
        args = { opts.yt_dlp_path, "--no-warnings", "-J", "--flat-playlist",
                 "--extractor-args", "youtubetab:approximate_date",
                 "--playlist-end", tostring(want),
                 "https://www.youtube.com/results?search_query=" .. url_encode(query) }
    else
        args = { opts.yt_dlp_path, "--no-warnings", "-J", "--flat-playlist",
                 "--extractor-args", "youtubetab:approximate_date",
                 "ytsearch" .. tostring(want) .. ":" .. query }
    end

    if temp_cookie_file then
        table.insert(args, 3, "--cookies")
        table.insert(args, 4, temp_cookie_file)
    else
        msg.warn("YT-Search: No cookie file; running search without authentication.")
    end




    state.fetching = true
    clear_feedback()
    if not keep_grid then clear_overlays() end
    local fw = mp.get_property_number("osd-width") or 1280
    local fh = mp.get_property_number("osd-height") or 720
    if not keep_grid then
        ov_ass.res_x, ov_ass.res_y = fw, fh
        local label = refreshing and "Refreshing... wait a moment"
            or ("Fetching: " .. fit_ellipsis(tostring(query), fw - 200, 50 / 18))
        ov_ass.data = string.format(
            "{\\an5}{\\pos(%d,%d)}{\\fs50\\b1}%s{\\b0}",
            math.floor(fw / 2), math.floor(fh / 2), escape_ass(label)
        )
        ov_ass:update()
        -- redraw once more in case the closing search box wiped it
        mp.add_timeout(0.3, function()
            if state.fetching then ov_ass:update() end
        end)
    end



    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        args = args,
        capture_stdout = true,
        capture_stderr = true,
    }, function(success, res, err)
        state.fetching = false
        refreshing = false

        if not success or not res or res.status ~= 0 or not res.stdout or res.stdout == "" then
            msg.error("yt-dlp failed: status=" .. tostring(res and res.status) .. " stderr=" .. tostring(res and res.stderr))
            local osd_w = mp.get_property_number("osd-width") or 1280
            local osd_h = mp.get_property_number("osd-height") or 720
            if keep_grid_failed("Refresh failed - check console") then return end
            ov_ass.data = string.format(
                "{\\an5}{\\pos(%d,%d)}{\\fs40\\1c&000000&\\3c" .. opts.c_error .. "\\bord3}Search Failed. Check console.",
                math.floor(osd_w / 2), math.floor(osd_h / 2)
            )
            ov_ass:update()
            restore_window()
            clear_ov_later(4)
            return
        end

        local ok, data = pcall(utils.parse_json, res.stdout)
        -- apply keep_playlists / keep_mixes / keep_channels (and set thumbnails)
        local entries = filter_entries((ok and type(data) == "table" and data.entries) or {})

        if #entries == 0 and not opts.search_results_uosc then
            if keep_grid_failed("Refresh: no results") then return end
            ov_ass.data = string.format(
                "{\\an5}{\\pos(%d,%d)}{\\fs40\\1c&000000&\\3c" .. opts.c_error .. "\\bord3}No results",
                math.floor(fw / 2), math.floor(fh / 2)
            )
            ov_ass:update()
            restore_window()
            clear_ov_later(3)
            return
        end

        if #entries > 0 then
            page_cache[cache_key] = entries
            disk_cache_save("search", search_id, entries)
        end
        render_page_from_entries(entries)
    end)
end

--------------------------------------------------------------------------
-- Init & bindings
--------------------------------------------------------------------------

mp.observe_property("osd-dimensions", "native", function(name, val)
    if state.active then draw_grid() end
end)

mp.observe_property("mouse-pos", "native", function(_, pos)
    -- hovering a video moves the purple selection border to it
    if state.active and not state.fetching and not mouse.menu_open and pos and pos.hover then
        local i = item_at(pos.x, pos.y)
        if i and i ~= state.cursor then
            state.cursor = i
            draw_grid()
        end
    end

    local over = false
    if state.active and pos and pos.hover then
        over = pos.x >= hint_box.x1 and pos.x <= hint_box.x2
            and pos.y >= hint_box.y1 and pos.y <= hint_box.y2
        -- keep it open while the pointer is over the revealed text too
        if hint_hover and not over then
            over = pos.x >= hint_box.x1 and pos.x <= hint_box.x2 + 900
                and pos.y >= hint_box.y1 and pos.y <= hint_box.y2
        end
    end
    if over ~= hint_hover then
        hint_hover = over
        if state.active then draw_grid() end
    end

    local nover = false
    if opts.page_buttons and state.active and not mouse.menu_open and pos and pos.hover then
        for which, b in pairs(nav_box) do
            if b.x2 > 0 and pos.x >= b.x1 and pos.x <= b.x2 and pos.y >= b.y1 and pos.y <= b.y2
               and (which ~= "prev" or state.page > 1) then
                nover = which
            end
        end
    end
    if nover ~= nav_hover then
        nav_hover = nover
        if state.active then draw_grid() end
    end
end)

refresh_cookies_from_browser(function(new_file, reused)
    if new_file then
        if reused then
            msg.info("YT-Search: Using saved cookies (no refresh needed).")
        else
            msg.info("YT-Search: Cookies refreshed from browser.")
        end
    else
        if not temp_cookie_file then
            msg.error("YT-Search: No cookie file available after initial refresh.")
        else
            msg.warn("YT-Search: Initial cookie refresh failed; using existing cookies.")
        end
    end
end)

--------------------------------------------------------------------------
-- uosc menu integration
--------------------------------------------------------------------------


local last_search = ""

local function run_search(query)
    if query == nil or query:match("^%s*$") then return end
    last_search = query
    cleanup_thumbnail_cache()
    if opts.search_results_uosc then
        show_standalone_feedback("Searching YouTube...", 15)
    else
        resize_for_grid()
    end
    fetch_and_render("search", query, 1)
end

local function open_search_prompt()
    if state.active then
        close_grid()
        return
    end

    clear_cache()

    if opts.uosc_search then
        local self = mp.get_script_name()
        mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json({
            type = "yt_search",
            title = "Search YouTube",
            palette = true,
            search_debounce = "submit",
            search_suggestion = last_search,
            on_search = { "script-message-to", self, "yt-search-submit" },
            items = {
                { title = "Type a search and press Enter", muted = true, selectable = false },
            },
        }))
        return
    end

    input.get({
        prompt = "Search YouTube:",
        default_text = last_search,
        submit = run_search,
    })
end

mp.register_script_message("yt-search-submit", function(query)
    mp.commandv("script-message-to", "uosc", "close-menu", "yt_search")
    run_search(query)
end)



open_uosc_results = function(entries, query)
    ov_ass:remove()
    clear_feedback()
    local self = mp.get_script_name()
    local items = {}

    for _, e in ipairs(entries) do
        local url = entry_url(e)
        if url then
            local channel = e.channel or e.uploader or ""
            local dur = e.dur_str or (e.duration and e.duration > 0 and fmt_duration(e.duration)) or ""
            local hint = channel
            if dur ~= "" then
                hint = (hint ~= "" and (hint .. "  •  ") or "") .. dur
            end
            if classify(e) == "channel" then
                local subs = fmt_count(e.channel_follower_count)
                table.insert(items, {
                    title = "👤 " .. (e.title or "(channel)"),
                    hint = "Channel" .. (subs and (" • " .. subs .. " subs") or ""),
                    value = { "script-message-to", self, "yt-channel-menu", url,
                              e.title or "", channel_id_of(e) or "" },
                })
            elseif classify(e) == "playlist" or classify(e) == "mix" then
                local pk = classify(e)
                table.insert(items, {
                    title = (pk == "mix" and "📻 " or "📋 ") .. (e.title or "(no title)"),
                    hint = pk == "mix" and "Mix" or "Playlist",
                    value = { "script-message-to", self, "yt-playlist", pk, url, e.title or "" },
                })
            else
                table.insert(items, {
                    title = e.title or "(no title)",
                    hint = hint,
                    value = { "script-message-to", self, "yt-play", url },
                })
            end
        end
    end

    if #items == 0 then
        show_standalone_feedback("No results", 3)
        return
    end

    mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json({
        type = "yt_results",
        title = "Search: " .. tostring(query),
        items = items,
    }))
end

mp.register_script_message("yt-play", function(url)
    mp.commandv("loadfile", url, "replace")
end)

-- Right-click menu: back to normal once the menu is gone
local function finish_context_menu()
    mouse.menu_open = false
    mouse.nav = false
    if state.active then
        bind_keys()
        draw_grid()   -- the whole grid comes back
    end
end

mp.register_script_message("yt-ctx-closed", function(closed_type)
    if closed_type == "yt_dl_formats" then mouse.choose_token = mouse.choose_token + 1 end
    if mouse.followup then
        -- the menu that handed over to the quality list closing must not bring the grid back
        if closed_type ~= mouse.followup then return end
        mouse.followup = nil
    end
    finish_context_menu()
end)

mp.register_script_message("yt-ctx", function(action)
    local e, i = mouse.menu_entry, mouse.menu_idx
    if not e then return end
    local url = entry_url(e)
    if not url then
        finish_context_menu()
        return
    end

    if action == "play" then
        mouse.menu_open = false
        mp.commandv("loadfile", url, "replace")
        back_stack = {}
        if state.active then close_grid() end
        return
    elseif action == "open" then
        finish_context_menu()
        if state.active and state.results[i] == e then
            state.cursor = i
            execute_selection(false)
        end
        return
    elseif action == "append" then
        playlist_bypass[url] = true
        mp.commandv("loadfile", url, "append-play")
        notify("Added to playlist: " .. short_title(e))
    elseif action == "copy" then
        copy_to_clipboard(url, function(ok)
            notify(ok and ("Link copied: " .. url) or "Copy failed (see console)", 3)
        end)
    elseif action == "download" then
        download_entry(e)
    end
    finish_context_menu()
end)

-- Popup shown when you pick a channel: Latest or Most popular (count is channel_video_count)
open_channel_menu = function(url, name, cid)
    local self = mp.get_script_name()
    local n = math.max(1, math.floor(tonumber(opts.channel_video_count) or 30))
    local function item(title, hint, icon, sort)
        return {
            title = title,
            hint = hint,
            icon = icon,
            value = { "script-message-to", self, "yt-channel", sort, url, name or "", cid or "" },
        }
    end
    mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json({
        type = "yt_channel",
        title = name or "Channel",
        items = {
            item("Latest " .. n .. " videos", "newest first", "schedule", "latest"),
            item("Most popular " .. n .. " videos", "most viewed", "trending_up", "popular"),
        },
    }))
end

mp.register_script_message("yt-channel-menu", function(url, name, cid)
    if url and url ~= "" then open_channel_menu(url, name, cid) end
end)

mp.register_script_message("yt-playlist", function(kind, url, name)
    if state.active or state.fetching then return end
    if not url or url == "" then return end
    back_stack = {}
    cleanup_thumbnail_cache()
    resize_for_grid()
    fetch_and_render("playlist", (kind or "playlist") .. "|" .. url .. "|" .. (name or ""), 1)
end)

mp.register_script_message("yt-channel", function(sort, url, name, cid)
    if state.active or state.fetching then return end
    if not url or url == "" then return end
    cleanup_thumbnail_cache()
    resize_for_grid()
    fetch_and_render("channel",
        (sort or "latest") .. "|" .. url .. "|" .. (cid or "") .. "|" .. (name or ""), 1)
end)




mp.register_script_message("yt-cookies-refresh-now", function()
    show_standalone_feedback("Refreshing cookies...", 15)
    refresh_cookies_from_browser(function(new_file)
        if new_file then
            show_standalone_feedback("Cookies refreshed", 3)
        else
            show_standalone_feedback("Cookie refresh failed - check console", 4)
        end
    end, true)
end)

-- Download submenu actions (args come from the menu items)
mp.register_script_message("yt-dl-run", function(kind, url, title, fmt)
    if not url or url == "" then return end
    start_download(url, title, { kind = kind, format = fmt })
end)

mp.register_script_message("yt-dl-choose", function(url, title)
    if not url or url == "" then return end
    local mtype = "yt_dl_formats"
    mouse.choose_token = mouse.choose_token + 1
    local my = mouse.choose_token
    mouse.followup = mtype     -- the grid stays aside while the menu that was just used closes

    -- the selected video stays on the left right away (no grid flash in between)
    if state.active then
        mouse.menu_open = true
        unbind_grid_keys()
        draw_grid()
    end

    local function menu_json(items)
        return utils.format_json({
            type = mtype,
            title = "Choose quality",
            items = items,
            on_close = { "script-message-to", mp.get_script_name(), "yt-ctx-closed", mtype },
        })
    end
    local function note(text)
        return { { title = text, muted = true, selectable = false } }
    end

    local menu_up, result = false, nil   -- result = items (or an error note) once yt-dlp answers

    fetch_formats(url, function(data)
        if my ~= mouse.choose_token then return end   -- menu closed meanwhile
        result = data and format_items(data, url, title) or note("Could not fetch formats (see console)")
        if menu_up then
            mp.commandv("script-message-to", "uosc", "update-menu", menu_json(result))
        end
    end)

    -- give the menu that was just used a moment to close, then show ours with a placeholder
    mp.add_timeout(0.25, function()
        if my ~= mouse.choose_token then return end
        mp.commandv("script-message-to", "uosc", "open-menu",
                    menu_json(result or note("Fetching available qualities...")))
        menu_up = true
    end)
end)

-- "start-end" -> "*start-end" for yt-dlp --download-sections (+ a safe file name tag)
local function parse_section(q)
    q = (q or ""):gsub("%s+", "")
    local a, b = q:match("^([^%-]*)%-(.*)$")
    if not a then return nil end
    local function ok(x) return x == "" or x:match("^%d+[%d:%.]*$") ~= nil end
    if not ok(a) or not ok(b) or (a == "" and b == "") then return nil end
    local from, to = (a == "" and "0" or a), (b == "" and "inf" or b)
    return "*" .. from .. "-" .. to, (from .. "-" .. to):gsub(":", ".")
end

mp.register_script_message("yt-dl-section", function(url, title)
    if not url or url == "" then return end
    -- give the menu that was just used a moment to close first
    mp.add_timeout(0.25, function()
        open_followup_menu({
            type = "yt_dl_section",
            title = "Download a section",
            palette = true,
            search_debounce = "submit",
            on_search = { "script-message-to", mp.get_script_name(), "yt-dl-section-submit", url, title or "" },
            items = {
                { title = "Type start-end and press Enter  (1:30-2:45, 90-150, 5:00-)", muted = true, selectable = false },
            },
        })
    end)
end)

mp.register_script_message("yt-dl-section-submit", function(url, title, query)
    mp.commandv("script-message-to", "uosc", "close-menu", "yt_dl_section")
    local section, suffix = parse_section(query)
    if not section then
        notify("Use start-end, e.g. 1:30-2:45", 4)
        return
    end
    start_download(url, title, { kind = "section", format = playing_format() or default_dl_format(),
                                 section = section, suffix = suffix })
end)

-- Same actions for the video that is PLAYING (bind them in input.conf with script-binding)
local function with_playing(fn)
    return function()
        local url, title = playing_url()
        if not url then
            notify("Current file is not a YouTube video", 3)
            return
        end
        fn(url, title)
    end
end

mp.add_key_binding(nil, "yt-download-menu", with_playing(function(url, title)
    open_followup_menu({ type = "yt_dl_menu", title = "Download", items = download_items(url, title) })
end))
mp.add_key_binding(nil, "yt-download-current", with_playing(function(url, title)
    start_download(url, title, { kind = "video", format = playing_format() or default_dl_format() })
end))
mp.add_key_binding(nil, "yt-download-choose", with_playing(function(url, title)
    mp.commandv("script-message-to", mp.get_script_name(), "yt-dl-choose", url, title or "")
end))
mp.add_key_binding(nil, "yt-download-default", with_playing(function(url, title)
    start_download(url, title, { kind = "video", format = default_dl_format() })
end))
mp.add_key_binding(nil, "yt-download-audio", with_playing(function(url, title)
    start_download(url, title, { kind = "audio" })
end))
mp.add_key_binding(nil, "yt-download-subs", with_playing(function(url, title)
    start_download(url, title, { kind = "subs" })
end))
mp.add_key_binding(nil, "yt-download-embed", with_playing(function(url, title)
    start_download(url, title, { kind = "embed", format = playing_format() or default_dl_format() })
end))
mp.add_key_binding(nil, "yt-download-section", with_playing(function(url, title)
    mp.commandv("script-message-to", mp.get_script_name(), "yt-dl-section", url, title or "")
end))
mp.add_key_binding(nil, "yt-refresh-cookies", function()
    mp.commandv("script-message-to", mp.get_script_name(), "yt-cookies-refresh-now")
end)

-- Paste / open a playlist or mix URL: show it as a grid instead of playing the first video
local function playlist_url_kind(u)
    if not u:match("^https?://") then return nil end
    if not (u:find("youtube.com", 1, true) or u:find("youtu.be", 1, true)) then return nil end
    local list = u:match("[?&]list=([%w_-]+)")
    if not list then return nil end
    if list:find("^RD") then return "mix" end
    if u:match("[?&]v=") or u:find("youtu.be/", 1, true) then return nil end   -- a video inside a playlist: play it
    return "playlist"
end

local function open_playlist_grid(url, kind)
    if state.fetching then return end
    if state.active then close_grid() end
    back_stack = {}
    cleanup_thumbnail_cache()
    resize_for_grid()
    fetch_and_render("playlist", kind .. "|" .. url .. "|" .. (kind == "mix" and "Mix" or "Playlist"), 1)
end

mp.add_hook("on_load", 5, function()
    if not opts.playlist_url_grid then return end
    local url = (mp.get_property("stream-open-filename") or ""):gsub("^ytdl://", "")
    if playlist_bypass[url] then return end
    local kind = playlist_url_kind(url)
    if not kind then return end
    msg.info("YT-Search: playlist URL -> grid (" .. kind .. "): " .. url)
    mp.set_property("stream-open-filename", "null://")   -- nothing plays
    mp.add_timeout(0.05, function()
        open_playlist_grid(url, kind)
        mp.add_timeout(0.5, function()   -- drop the empty entry the paste left in the playlist
            if (mp.get_property("path") or ""):gsub("^ytdl://", "") == url then
                mp.commandv("playlist-remove", "current")
            end
        end)
    end)
end)

-- Refresh thumbnails: delete the saved thumbnail files, and re-download the ones on screen if the grid is open
local function refresh_thumbnails()
    local removed = 0
    for _, name in ipairs(utils.readdir(thumb_dir, "files") or {}) do
        if name:match("%.bgra$") or name:match("%.jpg$") then
            if os.remove(thumb_dir .. "/" .. name) then removed = removed + 1 end
        end
    end
    state.thumbnail_status = {}
    msg.info("YT-Search: thumbnail cache cleared (" .. removed .. " files)")

    if state.active then
        clear_overlays()
        for _, e in ipairs(state.results) do
            if e.id then
                local ekind = classify(e)
                if not e.thumb_url and ekind ~= "video" and ekind ~= "channel" then
                    e.thumb_tried = true
                    resolve_first_video(e, function()
                        if state.active then fetch_thumbnail(e.id, state.page, e.thumb_url) end
                    end)
                else
                    fetch_thumbnail(e.id, state.page, e.thumb_url)
                end
            end
        end
        draw_grid()
        show_feedback("Refreshing thumbnails...")
    else
        show_standalone_feedback("Thumbnails refreshed (re-downloaded when shown)", 3)
    end
end

mp.register_script_message("yt-refresh-thumbnails", refresh_thumbnails)
mp.add_key_binding(nil, "yt-refresh-thumbnails", refresh_thumbnails)

-- ONE "Related videos" entry whose submenu holds the six related sources.
-- make_value(feed) -> uosc command; is_active(feed) -> bool (optional)
local function related_menu_item(make_value, is_active)
    local sub = {}
    for _, f in ipairs(FEEDS) do
        if f.group == "related" then
            sub[#sub + 1] = {
                title = f.short or f.label, hint = f.hint, icon = f.icon or "video_library",
                active = is_active and is_active(f) or nil,
                value = make_value(f),
            }
        end
    end
    return { title = "Related videos", icon = "playlist_add", items = sub }
end

local feed_icons = {
    home = "home",
    subscriptions = "subscriptions",
    history = "history",
    watch_later = "watch_later",
    liked = "thumb_up",
    my_playlist = "queue_music",
    related_all = "playlist_add",
    related_tab = "queue",
    related_search = "search",
    related_foryou = "person",
    related_channel = "video_library",
    related_recent = "schedule",
}

-- Short description of last_grid for the menu hint
local function last_grid_label()
    if not last_grid then return nil end
    local q = tostring(last_grid.query)
    if last_grid.mode == "search" then
        return "Search: " .. q
    elseif last_grid.mode == "playlist" then
        local pkind, _, pname = q:match("^(%w+)|([^|]*)|(.*)$")
        return (pkind == "mix" and "Mix: " or "Playlist: ") .. ((pname and pname ~= "") and pname or "")
    elseif last_grid.mode == "channel" then
        local _, _, _, cname = q:match("^(%w+)|([^|]*)|([^|]*)|(.*)$")
        return cname or "Channel"
    end
    for _, f in ipairs(FEEDS) do
        if f.key == q then return f.label end
    end
    return q
end

-- Reopen the grid you had open last: search, home, watch later, playlist / mix, channel...
local function open_last_grid()
    if state.active or state.fetching or feed_menu.active then return end
    if not last_grid then
        notify("No previous window yet", 3)
        return
    end
    if last_grid.mode == "feed" and not cookies_ready then
        show_cookies_not_ready_feedback()
        return
    end
    back_stack = {}
    for i, v in ipairs(last_grid.back) do back_stack[i] = v end
    cleanup_thumbnail_cache()
    resize_for_grid()
    fetch_and_render(last_grid.mode, last_grid.query, last_grid.page)
end

mp.register_script_message("yt-open-last", open_last_grid)
mp.add_key_binding(nil, "yt-open-last", open_last_grid)

local function open_uosc_feed_menu()
    if state.active then
        close_grid()
        return
    end

    local self = mp.get_script_name()
    local items = {
        {
            title = "Search YouTube",
            hint = opts.search_key,
            icon = "search",
            value = { "script-message-to", self, "yt-search" },
        },
    }

    local related_done = false
    for _, feed in ipairs(FEEDS) do
        if feed.group == "related" then
            if not related_done then
                related_done = true
                table.insert(items, related_menu_item(function(f)
                    return { "script-message-to", self, "yt-feed", f.key }
                end))
            end
        else
            table.insert(items, {
                title = feed.label,
                icon = feed_icons[feed.key] or "video_library",
                value = { "script-message-to", self, "yt-feed", feed.key },
            })
        end
    end

    -- Download the video that is playing right now; opens the full download options
    do
        local purl, ptitle = playing_url()
        if purl and opts.download_menu then
            table.insert(items, {
                title = "Download current video",
                icon = "download",
                items = download_items(purl, ptitle),
            })
        else
            table.insert(items, {
                title = "Download current video",
                hint = purl and "enable download_menu" or "no YouTube video playing",
                icon = "download", muted = true, selectable = false,
            })
        end
    end

    table.insert(items, {
        title = "Open last window",
        hint = last_grid_label(),
        icon = "restore_page",
        value = { "script-message-to", self, "yt-open-last" },
    })

    table.insert(items, {
        title = "Refresh cookies",
        icon = "refresh",
        value = { "script-message-to", self, "yt-cookies-refresh-now" },
    })

    mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json({
        type = "yt_feeds",
        title = "YouTube",
        items = items,
    }))
end

-- "Browse" button / G key: jump to another page without closing the grid first
open_nav_menu = function()
    if not state.active or mouse.menu_open or not opts.use_uosc then return end
    local self = mp.get_script_name()
    local items = {
        {
            title = "Search YouTube", hint = opts.search_key, icon = "search",
            active = state.mode == "search",
            value = { "script-message-to", self, "yt-nav", "search" },
        },
    }
    local related_done = false
    for _, feed in ipairs(FEEDS) do
        if feed.group == "related" then
            if not related_done then
                related_done = true
                table.insert(items, related_menu_item(function(f)
                    return { "script-message-to", self, "yt-nav", "feed", f.key }
                end, function(f) return state.mode == "feed" and state.query == f.key end))
            end
        else
            table.insert(items, {
                title = feed.label,
                icon = feed_icons[feed.key] or "video_library",
                active = state.mode == "feed" and state.query == feed.key,
                value = { "script-message-to", self, "yt-nav", "feed", feed.key },
            })
        end
    end
    mouse.nav = true
    nav_hover = false
    open_followup_menu({ type = "yt_nav", title = "Go to", items = items })
end

mp.register_script_message("yt-nav", function(kind, key)
    mouse.nav, mouse.menu_open = false, false
    if kind == "search" then
        back_stack = {}
        close_grid()
        mp.add_timeout(0.25, open_search_prompt)
    elseif kind == "feed" then
        if state.active and state.mode == "feed" and state.query == key then
            finish_context_menu()    -- already on this page
            return
        end
        back_stack = {}
        -- keep the enlarged window while switching pages (close_grid would shrink it back)
        local geo = state.saved_geometry
        state.saved_geometry = nil
        close_grid()
        state.saved_geometry = geo
        if not cookies_ready then restore_window() end
        open_feed_direct(key)
    end
end)

mp.register_script_message("yt-feed", function(feed_key)
    open_feed_direct(feed_key)
end)

mp.register_script_message("yt-search", open_search_prompt)
mp.register_script_message("yt-menu", open_uosc_feed_menu)

-- Related videos as a uosc control-bar button: add  button:yt_related  to uosc's controls=
local function open_related_menu()
    if state.active or state.fetching then return end
    if not playing_url() then
        notify("Current file is not a YouTube video", 3)
        return
    end
    local self = mp.get_script_name()
    local menu = related_menu_item(function(f) return { "script-message-to", self, "yt-feed", f.key } end)
    mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json({
        type = "yt_related", title = "Related videos", items = menu.items,
    }))
end

local function sync_related_button()
    local p = (mp.get_property("path") or ""):gsub("^ytdl://", "")
    local is_yt = p:find("youtube.com", 1, true) or p:find("youtu.be", 1, true)
        or (#p == 11 and p:match("^[%w_-]+$") ~= nil)
    mp.commandv("script-message-to", "uosc", "set-button", "yt_related", utils.format_json({
        icon = "queue", tooltip = "Related videos",
        command = "script-message-to " .. mp.get_script_name() .. " yt-related",
        hide = not is_yt,
    }))
end
mp.observe_property("path", "string", sync_related_button)
mp.register_script_message("yt-related", open_related_menu)
mp.add_key_binding(nil, "yt-related", open_related_menu)

mp.add_key_binding(opts.search_key, "mpv-youtube-search", open_search_prompt)

mp.add_key_binding(feed_menu_key, "mpv-youtube-feed-menu", function()
    if opts.use_uosc then
        open_uosc_feed_menu()
    else
        open_feed_menu()
    end
end)

register_direct_feed_keys()

--------------------------------------------------------------------------
-- Comments overlay (toggle with opts.comments_key, or bind "yt-comments" in input.conf)
-- Everything lives in one table + a do-block so it does not use up Lua's 200-local limit.
--------------------------------------------------------------------------
do
    local C = {
        visible = false, loading = false, scroll = 1, items = {}, total = 0,
        vid = nil, token = 0, handle = nil, err = nil, last_visible = 1,
        cache = {},
        ov = mp.create_osd_overlay("ass-events"),
        keys = {},
    }

    function C.esc(t)
        t = tostring(t or "")
        t = t:gsub("\r", ""):gsub("\\", "/"):gsub("{", "("):gsub("}", ")")
        return t
    end

    -- "RRGGBB" -> ASS "&HBBGGRR&" (falls back to the default if the value is not a valid hex colour)
    function C.col(hex, default)
        local r, g, b = tostring(hex or ""):match("^#?(%x%x)(%x%x)(%x%x)$")
        if not r then r, g, b = default:match("^(%x%x)(%x%x)(%x%x)$") end
        return "&H" .. b .. g .. r .. "&"
    end

    function C.fmt_num(n)
        n = tonumber(n) or 0
        if n >= 1000000 then return string.format("%.1fM", n / 1000000) end
        if n >= 1000 then return string.format("%.1fK", n / 1000) end
        return tostring(math.floor(n))
    end

    local CHAR = "[%z\1-\127\194-\244][\128-\191]*"

    -- relative width of one character (a normal letter = 1)
    local function cw(ch)
        local b = ch:byte(1)
        if b < 128 then return (b >= 65 and b <= 90) and 1.3 or 1 end   -- capitals are wider
        if b >= 240 or (b >= 227 and b <= 237) then return 1.8 end        -- emoji / CJK / Hangul
        return 1
    end

    local function wlen(str)
        local n = 0
        for ch in str:gmatch(CHAR) do n = n + cw(ch) end
        return n
    end

    -- word wrap by (weighted) character count; returns a list of lines
    function C.wrap(text, width, max_lines)
        local lines = {}
        for para in (text .. "\n"):gmatch("(.-)\n") do
            local cur, curlen = "", 0
            for word in para:gmatch("%S+") do
                local wl = wlen(word)
                while wl > width do   -- very long word: hard split
                    if curlen > 0 then lines[#lines + 1] = cur; cur, curlen = "", 0 end
                    local acc, accw = {}, 0
                    for ch in word:gmatch(CHAR) do
                        local w = cw(ch)
                        if accw + w > width and #acc > 0 then break end
                        acc[#acc + 1] = ch
                        accw = accw + w
                    end
                    local head = table.concat(acc)
                    lines[#lines + 1] = head
                    word = word:sub(#head + 1)
                    wl = wlen(word)
                end
                if curlen == 0 then
                    cur, curlen = word, wl
                elseif curlen + 1 + wl <= width then
                    cur, curlen = cur .. " " .. word, curlen + 1 + wl
                else
                    lines[#lines + 1] = cur
                    cur, curlen = word, wl
                end
            end
            lines[#lines + 1] = cur
        end
        if #lines > max_lines then
            local up = unpack or table.unpack
            lines = { up(lines, 1, max_lines) }
            lines[#lines] = lines[#lines] .. " ..."
        end
        return lines
    end

    function C.draw(status)
        local W = mp.get_property_number("osd-width") or 1280
        local H = mp.get_property_number("osd-height") or 720
        C.ov.res_x, C.ov.res_y = W, H

        -- Font size and wrap width are computed exactly as before, so line breaks stay the same.
        local pad = math.floor(H / 40)
        local fs = math.max(16, math.floor(H / 34))
        local old_pw = math.min(math.floor(W * 0.46), 720)
        local width_chars = math.max(20, math.floor((old_pw - 2 * pad) / (fs * 0.52)))
        -- The panel hugs the right edge and is only as wide as the text needs.
        -- comments_char_width = average glyph width / font size; comments_right_margin = space kept at the edge.
        local cwf = tonumber(opts.comments_char_width) or 0.32
        local margin = math.max(0, tonumber(opts.comments_right_margin) or 30)
        local pw = math.min(old_pw + margin, math.floor(width_chars * fs * cwf) + 2 * pad + margin)
        local px = W - pw

        -- Vertical budget in "font-size units": every page is filled to this same height.
        local frac = math.min(0.95, math.max(0.3, tonumber(opts.comments_height) or 0.75))
        local head_u, foot_u, gap_u = (fs + 2) / fs, 0.8, 0.5
        local budget = (H * frac - 2 * pad) / fs - head_u - foot_u

        local out = {}
        -- Background: drawn from its own origin and clipped to the panel, so it can only ever cover px..W.
        out[#out + 1] = string.format(
            "{\\an7\\pos(%d,0)\\clip(%d,0,%d,%d)\\bord0\\shad0\\3a&HFF&\\4a&HFF&\\1c&H000000&\\1a&H38&\\p1}m 0 0 l %d 0 %d %d 0 %d{\\p0}",
            px, px, W, H, pw, pw, H, H)

        local body = {}
        local head_col = opts.c_comments_header
        local name_col = opts.c_comments_name
        body[#body + 1] = string.format("{\\b1\\fs%d\\1c%s}Comments (%s)%s", fs + 2, head_col,
            C.sort == "new" and "New" or "Top",
            C.total > 0 and ("  (" .. C.total .. ")") or "")

        if status then
            body[#body + 1] = string.format("{\\b0\\fs%d\\1c&HFFFFFF&}%s", fs, C.esc(status))
        else
            local function add_line(l)
                body[#body + 1] = string.format("{\\b0\\fs%d\\1c&HFFFFFF&}%s", fs, C.esc(l))
            end
            local function add_header(c)
                local who = (c.pinned and "[pinned] " or "") .. C.esc(c.author)
                local meta = {}
                if c.time and c.time ~= "" then meta[#meta + 1] = C.esc(c.time) end
                if (c.likes or 0) > 0 then meta[#meta + 1] = "+" .. C.fmt_num(c.likes) end
                body[#body + 1] = string.format("{\\b1\\fs%d\\1c%s}%s{\\b0\\1c&HB4B4B4&}  %s",
                    fs, name_col, who, table.concat(meta, "  "))
            end
            local function add_gap(n)
                for _ = 1, n do body[#body + 1] = string.format("{\\fs%d} ", math.floor(fs * gap_u)) end
            end

            local used, i = 0, C.scroll
            local last_shown, next_start = C.scroll - 1, C.scroll
            while i <= #C.items do
                local c = C.items[i]
                local lines = C.wrap(c.text, width_chars, 9)
                local full = 1 + #lines + gap_u
                local room = budget - used
                if full <= room + 0.001 then
                    add_header(c)
                    for _, l in ipairs(lines) do add_line(l) end
                    add_gap(1)
                    used = used + full
                    last_shown, next_start = i, i + 1
                    i = i + 1
                else
                    -- Not enough room for the whole comment: fill the leftover space with its
                    -- first lines so every page ends at the same height. It starts the next page in full.
                    local n = math.min(math.floor(room - 1 + 0.001), #lines)
                    if n >= 2 then
                        add_header(c)
                        for k = 1, n do
                            add_line(k == n and n < #lines and (lines[k] .. " ...") or lines[k])
                        end
                        used = used + 1 + n
                        last_shown = i
                        next_start = (n < #lines) and i or (i + 1)
                    end
                    break
                end
            end
            -- pad the rest with blank space (e.g. last page) so the footer never moves
            add_gap(math.max(0, math.floor((budget - used) / gap_u + 0.001)))

            C.last_visible = math.max(last_shown, C.scroll)
            C.next_start = next_start
            body[#body + 1] = string.format(
                "{\\b0\\fs%d\\1c&H999999&}%d-%d of %d   Up/Down scroll   PgUp/PgDn page   Esc close",
                math.floor(fs * 0.8), math.min(C.scroll, #C.items), C.last_visible, #C.items)
        end

        out[#out + 1] = string.format("{\\an7\\pos(%d,%d)\\q2\\bord0\\shad0\\3a&HFF&\\4a&HFF&}%s",
            px + pad, pad, table.concat(body, "\\N"))
        C.ov.data = table.concat(out, "\n")
        C.ov:update()
    end

    function C.page(dir)
        if not C.visible or #C.items == 0 then return end
        local nxt = math.max(C.next_start or (C.scroll + 1), C.scroll + 1)
        if dir > 0 then
            if nxt > #C.items then return end          -- already on the last page
            C.scroll_by(nxt - C.scroll)
        else
            C.scroll_by(-math.max(1, nxt - C.scroll))
        end
    end

    function C.scroll_by(n)
        if not C.visible or #C.items == 0 then return end
        C.scroll = math.max(1, math.min(#C.items, C.scroll + n))
        C.draw()
    end

    local function bind(key, name, fn)
        mp.add_forced_key_binding(key, name, fn, { repeatable = true })
        C.keys[#C.keys + 1] = name
    end

    function C.close()
        if C.handle then mp.abort_async_command(C.handle); C.handle = nil end
        C.token = C.token + 1
        C.visible, C.loading = false, false
        for _, name in ipairs(C.keys) do mp.remove_key_binding(name) end
        C.keys = {}
        C.ov:remove()
        C.sync_button()
    end

    function C.parse(stdout)
        local line
        for l in tostring(stdout or ""):gmatch("[^\r\n]+") do
            if l:match("^%s*[%[n]") then line = l end   -- the JSON array (or "null")
        end
        if not line then return nil end
        local data = utils.parse_json(line)
        if type(data) ~= "table" then return {} end
        local items = {}
        for _, c in ipairs(data) do
            if c.parent == nil or c.parent == "root" then
                items[#items + 1] = {
                    author = c.author or "?", text = c.text or "",
                    likes = c.like_count, time = c._time_text,
                    pinned = c.is_pinned, ts = c.timestamp,
                }
            end
        end
        return items
    end

    function C.fetch(url, vid, sort)
        local n = math.max(1, math.floor(tonumber(opts.comments_count) or 40))
        sort = (sort == "new") and "new" or "top"
        local args = {
            opts.yt_dlp_path, "--no-warnings", "--no-playlist", "--skip-download",
            "--write-comments",
            "--extractor-args", string.format("youtube:max_comments=%d,%d,0,0;comment_sort=%s", n, n, sort),
            "--print", "%(comments)j",
        }
        if temp_cookie_file then
            table.insert(args, 2, "--cookies")
            table.insert(args, 3, temp_cookie_file)
        end
        args[#args + 1] = url

        C.token = C.token + 1
        local my = C.token
        C.loading, C.err = true, nil
        C.draw("Loading comments...")

        C.handle = mp.command_native_async({
            name = "subprocess", playback_only = false, args = args,
            capture_stdout = true, capture_stderr = true,
        }, function(success, res)
            if my ~= C.token then return end   -- closed or superseded meanwhile
            C.handle, C.loading = nil, false
            if not success or not res or res.status ~= 0 then
                msg.error("YT-Comments: yt-dlp failed: " .. tostring(res and res.stderr))
                C.draw("Could not load comments (see console).")
                return
            end
            local items = C.parse(res.stdout)
            if not items then
                C.draw("Could not read comments (see console).")
                msg.error("YT-Comments: unexpected output: " .. tostring(res.stdout):sub(1, 300))
                return
            end
            C.items, C.total, C.scroll = items, #items, 1
            C.cache[vid .. "|" .. sort] = { t = os.time(), items = items }
            if #items == 0 then C.draw("No comments (disabled, or none yet).") else C.draw() end
        end)
    end

    -- True only for YouTube (the old check accepted any http stream)
    function C.is_youtube()
        local p = (mp.get_property("path") or ""):gsub("^ytdl://", "")
        if p:find("youtube.com", 1, true) or p:find("youtu.be", 1, true) then return true end
        return #p == 11 and p:match("^[%w_-]+$") ~= nil
    end

    -- uosc control-bar button (controls=...,button:yt_comments,...): shown only on YouTube,
    -- lit up while the panel is open.
    function C.sync_button()
        mp.commandv("script-message-to", "uosc", "set-button", "yt_comments", utils.format_json({
            icon = "comment",
            tooltip = "Comments",
            active = C.visible,
            command = "script-message-to " .. mp.get_script_name() .. " yt-comments",
            hide = not C.is_youtube(),
        }))
    end

    -- Step 2: the sort was chosen in the uosc menu; load and show that list
    function C.open(sort)
        if C.visible then return end
        sort = (sort == "new") and "new" or "top"
        local url = C.is_youtube() and playing_url()
        if not url then
            notify("Current file is not a YouTube video", 3)
            return
        end
        local vid = current_video_id() or url
        C.vid, C.visible, C.scroll, C.sort = vid, true, 1, sort
        C.sync_button()
        C.items, C.total = {}, 0

        bind("UP", "yt-comments-up", function() C.scroll_by(-1) end)
        bind("DOWN", "yt-comments-down", function() C.scroll_by(1) end)
        bind("WHEEL_UP", "yt-comments-wup", function() C.scroll_by(-1) end)
        bind("WHEEL_DOWN", "yt-comments-wdown", function() C.scroll_by(1) end)
        bind("PGUP", "yt-comments-pgup", function() C.page(-1) end)
        bind("PGDWN", "yt-comments-pgdn", function() C.page(1) end)
        bind("ESC", "yt-comments-esc", C.close)

        local ttl = (tonumber(opts.comments_cache_minutes) or 0) * 60
        local hit = C.cache[vid .. "|" .. sort]
        if hit and ttl > 0 and (os.time() - hit.t) < ttl then
            C.items, C.total = hit.items, #hit.items
            if #hit.items == 0 then C.draw("No comments (disabled, or none yet).") else C.draw() end
        else
            C.fetch(url, vid, sort)
        end
    end

    -- Step 1: the comments button / key asks New or Top in a uosc menu, or opens straight away (closes the panel if it is open)
    function C.toggle()
        if C.visible then C.close(); return end
        if state.active then
            notify("Close the grid first", 3)
            return
        end
        if not (C.is_youtube() and playing_url()) then
            notify("Current file is not a YouTube video", 3)
            return
        end
        -- no question asked (comments_ask_sort = false, or no uosc menu available): open with comments_sort
        if not opts.comments_ask_sort or not opts.use_uosc then
            C.open(opts.comments_sort)
            return
        end
        local self = mp.get_script_name()
        local default_new = opts.comments_sort == "new"
        mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json({
            type = "yt_comments_sort",
            title = "Comments",
            items = {
                { title = "Top comments", hint = "most liked first", icon = "thumb_up", active = not default_new,
                  value = { "script-message-to", self, "yt-comments-open", "top" } },
                { title = "New comments", hint = "newest first", icon = "schedule", active = default_new,
                  value = { "script-message-to", self, "yt-comments-open", "new" } },
            },
        }))
    end

    mp.register_event("end-file", function() if C.visible then C.close() end end)
    mp.observe_property("path", "string", function() C.sync_button() end)       -- show/hide the button per file
    mp.register_script_message("uosc-version", function() C.sync_button(); sync_related_button() end)   -- uosc (re)started after us
    mp.register_script_message("yt-comments", C.toggle)
    mp.register_script_message("yt-comments-open", C.open)
    mp.add_key_binding(opts.comments_key, "yt-comments", C.toggle)
end
