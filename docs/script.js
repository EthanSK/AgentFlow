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

  // The sea (beach and surf theme, Claude Fable 5.2; ride by Claude Opus 5.5,
  // 2026-12-10). index.html holds the scenery and styles.css draws it. The far
  // swells slide in CSS; this one frame loop owns the front swell and the surfer,
  // so the board is always on the water. Nothing moves with Reduce Motion or
  // without JavaScript: the CSS still picture stands.
  //   - The front swell slides right at 60px a second. Its foam line is
  //     y = -amp × cos(2π u / waveLength), u being the distance right of a crest
  //     (styles.css .swell-front draws the same wave).
  //   - The surfer rides that face: u swings between near the lip (~25px) and the
  //     trough (~215px), in an uneven rhythm, so he drops, bottom-turns, climbs
  //     back and floats at the top. His height comes straight from the curve.
  //   - He banks to the water's slope plus a pitch from his speed down or up the
  //     face, crouches low through the bottom turn, and his tail spray grows
  //     with speed and the turn.
  //   - He travels with the wave inside a band of whole waves centred on the
  //     window, fading out at its right end and back in at its left, so he stays
  //     in view on phones too and the wrap never moves him off his wave.
  //   - The Pause waves button toggles .waves-paused (which also stops the CSS
  //     swells) and swaps its two labels, both in index.html. The choice is
  //     remembered on this device; blocked localStorage just means it isn't.
  //   - The loop stops while the sea is out of view or the tab is hidden, and its
  //     clock stops with it, so the surfer resumes where he was.
  var sea = document.querySelector("[data-sea]");
  var wavesToggle = document.querySelector("[data-waves-toggle]");
  if (sea && !(reduceMotion && reduceMotion.matches)) {
    var docRoot = document.documentElement;
    var surfer = sea.querySelector("[data-surfer]");
    var frontSwell = sea.querySelector(".swell-front");
    var rider = surfer && surfer.querySelector(".surfer-rider");
    var spray = surfer && surfer.querySelector(".surfer-spray");
    var waveLength = 480;
    var amp = 22;
    var waveSpeed = 60;
    var wavesKey = "agentflow-waves";
    var clock = 0;
    var lastFrame = 0;
    var frame = 0;
    var resting = false;
    var boxLeft = 0;
    var boxWidth = 0;
    var seaWidth = 0;

    var sizeRide = function () {
      if (!surfer) return;
      // Layout positions; the running transform doesn't affect them.
      boxLeft = surfer.offsetLeft;
      boxWidth = surfer.offsetWidth;
      seaWidth = sea.clientWidth;
    };

    // Distance right of the crest at time t (seconds). Two harmonics plus a slow
    // drift of phase make each carve a little different: quick drops, a slower
    // climb and a float on the lip. Range stays inside 0-240 (crest to trough).
    var carve = function (t) {
      var a = t * 1.25 + 0.6 * Math.sin(t * 0.31);
      return 120 + 76 * Math.sin(a) + 20 * Math.sin(2 * a + 0.4 * Math.sin(t * 0.17));
    };

    var render = function () {
      var u = carve(clock);
      var v = (u - carve(clock - 0.05)) / 0.05; // px/s down (+) or up (-) the face
      var k = 2 * Math.PI / waveLength;
      var y = -amp * Math.cos(k * u);
      var slope = Math.atan(amp * k * Math.sin(k * u)) * 180 / Math.PI;
      var pitch = Math.max(-9, Math.min(9, v * 0.06));
      var turn = Math.max(0, Math.min(1, (u - 150) / 60)); // bottom turn
      var travel = waveSpeed * clock;

      if (frontSwell) {
        frontSwell.style.transform = "translate3d(" + (travel % waveLength).toFixed(2) + "px,0,0)";
      }
      if (!surfer) return;

      // He rides within a band of whole waves centred on the window, no wider
      // than the window rounded down (one wave on a phone), so he stays mostly
      // in view. At the band's right end he fades out and fades back in at its
      // left end, one whole number of waves back, so his height is unchanged.
      var span = waveLength * Math.max(1, Math.floor((seaWidth + boxWidth) / waveLength));
      var lo = (seaWidth - span) / 2 - boxWidth / 2;
      var p = boxLeft + travel + u - 120 - lo;
      p = ((p % span) + span) % span;
      var x = lo + p;
      surfer.style.opacity = Math.max(0, Math.min(1, p / 50, (span - p) / 50)).toFixed(2);

      // The board is drawn at 10 degrees nose down.
      surfer.style.transform = "translate3d(" + (x - boxLeft).toFixed(2) + "px," + y.toFixed(2) + "px,0) rotate(" + (slope - 10 + pitch).toFixed(2) + "deg)";
      if (rider) {
        rider.setAttribute("transform", "translate(512 700) rotate(" + (-pitch * 0.6).toFixed(2) + ") scale(1 " + (1.03 - 0.13 * turn).toFixed(3) + ") translate(-512 -700)");
      }
      if (spray) {
        var gush = Math.min(1, Math.abs(v) / 120);
        spray.setAttribute("transform", "translate(280 690) scale(" + (0.55 + 0.45 * gush + 0.5 * turn).toFixed(3) + ") translate(-280 -690)");
        spray.setAttribute("opacity", (0.45 + 0.55 * Math.max(gush, turn)).toFixed(2));
      }
    };

    var isRunning = function () {
      return !resting && !document.hidden && !docRoot.classList.contains("waves-paused");
    };

    var tick = function (now) {
      frame = 0;
      if (!isRunning()) return;
      if (lastFrame) clock += Math.min(0.1, (now - lastFrame) / 1000);
      lastFrame = now;
      render();
      frame = window.requestAnimationFrame(tick);
    };

    var updateLoop = function () {
      if (isRunning()) {
        if (!frame) {
          lastFrame = 0;
          frame = window.requestAnimationFrame(tick);
        }
      } else if (frame) {
        window.cancelAnimationFrame(frame);
        frame = 0;
      }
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
    render();
    updateLoop();

    var resizeTimer = null;
    window.addEventListener("resize", function () {
      window.clearTimeout(resizeTimer);
      resizeTimer = window.setTimeout(function () {
        sizeRide();
        render();
      }, 150);
    });
    document.addEventListener("visibilitychange", updateLoop);

    if (wavesToggle) {
      wavesToggle.hidden = false;
      wavesToggle.addEventListener("click", function () {
        var paused = !docRoot.classList.contains("waves-paused");
        showPaused(paused);
        updateLoop();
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
          resting = !entry.isIntersecting;
          sea.classList.toggle("is-resting", resting);
        });
        updateLoop();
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
