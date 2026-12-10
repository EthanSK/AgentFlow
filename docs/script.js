(function () {
  "use strict";

  var reduceMotion = window.matchMedia
    ? window.matchMedia("(prefers-reduced-motion: reduce)")
    : null;

  // Real-time context demo. index.html already contains the finished example, so
  // the page is complete without JavaScript. This only hides those existing parts
  // and reveals them at their data-at times (ms). It must never hold demo or route
  // copy of its own. One pass lasts under five seconds and then stops, so the
  // moving content stays under WCAG 2.2.2's five-second limit; Replay restarts it.
  // The Mac screen's TextEdit selection is one of these parts: CSS withholds only
  // its cyan wash, so the highlight lands just before the recorder's Selected Text
  // cue. The rest of that scene is static and needs no script.
  var root = document.querySelector("[data-demo-root]");
  if (root) {
    var parts = Array.prototype.slice.call(root.querySelectorAll("[data-at]"));
    var replay = root.querySelector("[data-demo-replay]");
    var demo = root.querySelector("[data-demo]") || root;
    var stopAt = Number(root.getAttribute("data-stop-at")) || 0;
    var endAt = parts.reduce(function (latest, part) {
      return Math.max(latest, Number(part.getAttribute("data-at")) || 0);
    }, stopAt) + 350;
    var timers = [];

    var clearTimers = function () {
      timers.forEach(function (timer) {
        window.clearTimeout(timer);
      });
      timers = [];
    };

    var finish = function () {
      clearTimers();
      root.classList.remove("is-playing", "is-recording", "is-stopped");
      parts.forEach(function (part) {
        part.classList.remove("is-shown");
      });
    };

    // Hide every part without starting the clock (an empty recorder).
    var arm = function () {
      clearTimers();
      parts.forEach(function (part) {
        part.classList.remove("is-shown");
      });
      root.classList.remove("is-recording", "is-stopped");
      root.classList.add("is-playing");
      document.documentElement.classList.remove("demo-armed");
      // Apply the empty state before play() adds .is-recording again. Without this
      // flush, Replay during a pass would leave the waveform's CSS slide mid-way
      // while the words restart. — Claude Opus 5.5
      void root.offsetWidth;
    };

    var play = function () {
      arm();
      root.classList.add("is-recording");

      parts.forEach(function (part) {
        var at = Number(part.getAttribute("data-at")) || 0;
        timers.push(window.setTimeout(function () {
          part.classList.add("is-shown");
        }, at));
      });
      timers.push(window.setTimeout(function () {
        root.classList.remove("is-recording");
        root.classList.add("is-stopped");
      }, stopAt));
      timers.push(window.setTimeout(finish, endAt));
    };

    window.voiceInkDemoReady = true;

    if (replay) {
      replay.hidden = false;
      replay.addEventListener("click", play);
    }

    // Autoplay once, only when motion is welcome. Off screen, keep the recorder
    // empty until it scrolls into view so the reset never happens in sight.
    if (reduceMotion && reduceMotion.matches) {
      document.documentElement.classList.remove("demo-armed");
    } else {
      var rect = demo.getBoundingClientRect();
      var onScreen = rect.top < window.innerHeight * 0.8 && rect.bottom > 0;

      if (onScreen || !("IntersectionObserver" in window)) {
        play();
      } else {
        arm();
        var observer = new IntersectionObserver(function (entries) {
          var visible = entries.some(function (entry) {
            return entry.isIntersecting;
          });
          if (visible) {
            observer.disconnect();
            play();
          }
        }, { threshold: 0.4 });
        observer.observe(demo);
      }
    }
  }

  // The sea (beach and surf theme, Claude Fable 5.2, 2026-12-10). index.html holds
  // the scenery and styles.css draws and animates it; this only decides whether it
  // may move. The waves never move with Reduce Motion or without JavaScript.
  //   - .waves-on on <html> starts every wave animation in the same frame, which is
  //     what keeps the surfer on its wave.
  //   - The Pause waves button toggles .waves-paused and swaps its two labels, both
  //     of which live in index.html. The choice is remembered on this device; a
  //     blocked or full localStorage just means it isn't remembered.
  //   - The motion also rests while the sea is scrolled out of view, so it costs
  //     nothing while someone reads the rest of the page.
  //   - --ride-a and --ride-n (whole waves, 480px each) size the surfer's ride to the
  //     window: start just off the left edge, end just off the right. Both stay
  //     whole numbers, so resizing can never move the surfer off its wave.
  var sea = document.querySelector("[data-sea]");
  var wavesToggle = document.querySelector("[data-waves-toggle]");
  if (sea && !(reduceMotion && reduceMotion.matches)) {
    var docRoot = document.documentElement;
    var surfer = sea.querySelector("[data-surfer]");
    var waveLength = 480;
    var wavesKey = "agentflow-waves";

    var sizeRide = function () {
      if (!surfer) return;
      // offsetLeft/offsetWidth are layout positions, so the running ride (a
      // transform) doesn't affect them. Include the 90px carve so wrapping
      // happens outside the viewport even during a turn. — GPT-6.1 Sol
      var before = Math.ceil((surfer.offsetLeft + surfer.offsetWidth + 90) / waveLength);
      var after = Math.ceil((sea.clientWidth - surfer.offsetLeft + 90) / waveLength);
      sea.style.setProperty("--ride-a", String(Math.max(1, before)));
      sea.style.setProperty("--ride-n", String(Math.max(1, before) + Math.max(1, after)));
    };

    var readPaused = function () {
      try {
        return window.localStorage.getItem(wavesKey) === "paused";
      } catch (error) {
        return false;
      }
    };

    var showPaused = function (paused) {
      docRoot.classList.toggle("waves-paused", paused);
      if (!wavesToggle) return;
      Array.prototype.forEach.call(wavesToggle.querySelectorAll("[data-waves-label]"), function (face) {
        // While paused the button offers Play waves; while moving, Pause waves.
        face.hidden = (face.getAttribute("data-waves-label") === "play") !== paused;
      });
    };

    sizeRide();
    showPaused(readPaused());
    docRoot.classList.add("waves-on");

    var resizeTimer = null;
    window.addEventListener("resize", function () {
      window.clearTimeout(resizeTimer);
      resizeTimer = window.setTimeout(sizeRide, 150);
    });

    if (wavesToggle) {
      wavesToggle.hidden = false;
      wavesToggle.addEventListener("click", function () {
        var paused = !docRoot.classList.contains("waves-paused");
        showPaused(paused);
        try {
          if (paused) {
            window.localStorage.setItem(wavesKey, "paused");
          } else {
            window.localStorage.removeItem(wavesKey);
          }
        } catch (error) {
          // Not remembered; the button still works for this visit.
        }
      });
    }

    if ("IntersectionObserver" in window) {
      new IntersectionObserver(function (entries) {
        entries.forEach(function (entry) {
          sea.classList.toggle("is-resting", !entry.isIntersecting);
        });
      }).observe(sea);
    }
  }

  // Download button. The official latest published release (GitHub excludes drafts
  // and prereleases from /releases/latest) is the single source of truth. The ZIP URL
  // is taken from that release's own asset list, never built from the tag, so a
  // release whose ZIP hasn't finished uploading keeps the release-page fallback.
  // Any failure (offline, rate limit, unexpected shape) leaves the link and the
  // hidden version label exactly as index.html ships them.
  var downloadLink = document.querySelector("[data-release-download]");
  var releaseVersion = document.querySelector("[data-release-version]");
  if (downloadLink && releaseVersion && window.fetch) {
    var repo = "https://github.com/EthanSK/AgentFlow";
    window.fetch("https://api.github.com/repos/EthanSK/AgentFlow/releases/latest")
      .then(function (response) {
        return response.ok ? response.json() : null;
      })
      .then(function (release) {
        if (!release || release.draft || release.prerelease) return;
        var tag = release.tag_name;
        if (typeof tag !== "string" || !/^v\d+\.\d+\.\d+$/.test(tag)) return;
        var name = "AgentFlow-" + tag + "-mac-universal.zip";
        var expected = repo + "/releases/download/" + tag + "/" + name;
        var asset = (release.assets || []).filter(function (item) {
          return item && item.name === name && item.state === "uploaded" &&
            item.browser_download_url === expected;
        })[0];
        if (!asset) return;
        downloadLink.href = expected;
        releaseVersion.textContent = tag + " · ";
        releaseVersion.hidden = false;
      })
      .catch(function () {});
  }

  // Copy the build commands from the visible code block, not from a second copy.
  var copyButton = document.querySelector("[data-copy]");
  var copySource = document.querySelector("[data-copy-source]");
  if (copyButton && copySource) {
    var copyBar = document.querySelector("[data-copy-bar]");
    var copyStatus = document.querySelector("[data-copy-status]");
    var copyLabel = copyButton.textContent;
    var resetTimer = null;

    var showResult = function (label) {
      copyButton.textContent = label;
      if (copyStatus) copyStatus.textContent = label;
      window.clearTimeout(resetTimer);
      resetTimer = window.setTimeout(function () {
        copyButton.textContent = copyLabel;
        if (copyStatus) copyStatus.textContent = "";
      }, 1800);
    };

    var fallbackCopy = function (text) {
      var field = document.createElement("textarea");
      field.value = text;
      field.setAttribute("readonly", "");
      field.style.position = "fixed";
      field.style.opacity = "0";
      document.body.appendChild(field);
      field.select();
      var copied = false;
      try {
        copied = document.execCommand("copy");
      } catch (error) {
        copied = false;
      }
      field.remove();
      return copied;
    };

    if (copyBar) copyBar.hidden = false;

    copyButton.addEventListener("click", function () {
      var text = copySource.textContent.trim();
      if (navigator.clipboard && window.isSecureContext) {
        navigator.clipboard.writeText(text).then(function () {
          showResult("Copied");
        }, function () {
          showResult(fallbackCopy(text) ? "Copied" : "Failed to copy");
        });
      } else {
        showResult(fallbackCopy(text) ? "Copied" : "Failed to copy");
      }
    });
  }
}());
