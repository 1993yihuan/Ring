(function () {
  "use strict";

  var BASELINE_VERSION = "0.6.1";
  var REPO = "1993yihuan/Ring";
  var LANG_STORAGE_KEY = "ring-website-lang";
  var reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  var finePointer = window.matchMedia("(hover: hover) and (pointer: fine)").matches;

  var I18N = {
    zh: {
      htmlLang: "zh-Hans",
      docTitle: "Ring — 双击 Option / Command，即刻启动",
      navAria: "主导航",
      langSwitchAria: "界面语言切换",
      navFeatures: "功能",
      navGuide: "上手",
      navDownload: "下载",
      heroLead: "双击",
      heroTail: "，即刻启动",
      heroLede: "在光标处弹出圆环，免系统权限，开源免费；也支持自定义组合键与纯菜单栏模式。",
      ringDemoAria: "交互式 Ring 圆环演示，支持 3 到 8 个槽位切换与悬停返回上一个应用体验",
      floatPill: "3–8 槽位可调 · 悬停返回上一个应用",
      ringControlsAria: "圆环互动控制",
      slotCountGroupAria: "切换圆环槽位数量",
      slotCountLabel: "槽位",
      replayBloom: "预览「轻盈开合」",
      downloadArm: "下载 Apple 芯片版",
      downloadIntel: "下载 Intel 版",
      featuresHeading: "核心特性",
      card1Title: "零系统权限",
      card1Body: "免辅助功能与输入监控，支持可视化 DMG 拖放安装，装好即用。",
      card2Title: "六类动作与自定义图标",
      card2Body: "应用、网址、文件、快捷指令、6 项系统动作与边缘避让二层文件夹，支持自定义图标与显示名。",
      actionTileApp: "应用",
      actionTileWeb: "网址与 Deep Link",
      actionTileFile: "文件与文件夹",
      actionTileShortcut: "Apple 快捷指令",
      actionTileSystem: "6 项免权限系统动作",
      actionTileFolder: "同心外弧二层文件夹",
      card3Title: "悬停返回",
      card3Body: "悬停前台应用，松手或左键切回上一个。",
      returnFrom: "备忘录",
      returnTo: "返回 Safari",
      card4Title: "三种触发",
      card4Body: "双击 Option、Command 或自定义组合键。",
      customKeyLabel: "自定义",
      card5Title: "Dock / 菜单栏自由切换",
      card5Body: "支持纯菜单栏常驻、防失联互斥保护与原生开机自启动。",
      menuBarIconTitle: "Ring 菜单栏图标",
      menuBarMockLabel: "纯菜单栏常驻",
      card6Title: "双外观与三档圆环尺寸",
      card6Body: "浅色暖瓷与深色炭瓷随系统或手动锁定，支持紧凑、标准、宽松三档尺寸。",
      card7Title: "触控板切档触感反馈",
      card7Body: "指针划过主环槽位与外弧文件夹子项时触发 Force Touch 切档触感反馈。",
      card8Title: "中英双语界面",
      card8Body: "跟随系统语言，或随时固定为简体中文与 English，切换立即生效。",
      guideHeading: "三步上手",
      step1Title: "拖入应用程序",
      step1Body: "按芯片下载 DMG，顺着引导箭头把 Ring.app 拖进 Applications。",
      step2Title: "首次打开放行",
      step2Body: "遇系统提示时，在「隐私与安全性」点仍要打开。",
      step3Title: "抬手或点击启动",
      step3Body: "呼出圆环、指向槽位，松手或左键点击即执行。",
      downloadHeading: "开始使用 Ring",
      footerLicense: "MIT 开源协议",
      footerReleases: "全部版本",
      keyRollerTitle: "点击切换修饰键，悬停暂停滚动",
      keyRollerAria: function (cur, next) {
        return "触发修饰键：当前显示 " + cur + "，点击切换为 " + next;
      },
      returnLabel: function (prevApp) {
        return "返回 " + prevApp;
      },
      hintInitial: "当前模拟前台：备忘录 · 上一个应用：Safari · 悬停「备忘录」体验返回箭头",
      hintHoverReturn: function (prevApp) {
        return "已触发「悬停返回」：松手或点击即可切回 " + prevApp + "（不隐藏备忘录）";
      },
      hintHoverEmpty: "空位：松手不执行动作，可在设置中随时添加应用、网址、文件或锁屏",
      hintHoverApp: "当前模拟前台：备忘录 · 悬停「备忘录」可体验变身返回箭头",
      hintLeaveRestore: "移出已恢复「备忘录」原图标 · 悬停任意槽位继续体验",
      hintClickReturn: "模拟执行：已切回上一个应用 Safari，备忘录保持开启不隐藏",
      hintClickEmpty: "空位不会触发任何动作，按 Esc 或移回环心同样可取消",
      hintClickApp: function (name) {
        return "模拟启动：「" + name + "」已就绪（桌面端松手即启动）";
      },
      hintSlotCount: function (count) {
        return "已切换为 " + count + " 槽位均匀排布（Ring 支持 3–8 个可见位置）";
      },
      hintReduceMotion: "系统已开启「减弱动态效果」，Ring 将立即显示与收起",
      hintBloom: "正在演示「轻盈开合」居中缩放淡入动效（展开时长 0–2000ms 可调）",
      versionMeta: function (ver) {
        return "v" + ver + " · macOS 13 及更高 · 开源免费 · 首次打开需在系统设置中允许";
      },
      versionCompact: function (ver) {
        return "v" + ver + " · macOS 13+ · MIT 开源";
      },
      versionShort: function (ver) {
        return "v" + ver + " · macOS 13+";
      }
    },
    en: {
      htmlLang: "en",
      docTitle: "Ring — Double-tap Option / Command to launch",
      navAria: "Main navigation",
      langSwitchAria: "Switch language",
      navFeatures: "Features",
      navGuide: "Guide",
      navDownload: "Download",
      heroLead: "Double-tap",
      heroTail: "to launch",
      heroLede: "A cursor-centered radial launcher for macOS—zero system permissions, open source, with custom shortcuts and menu-bar-only mode.",
      ringDemoAria: "Interactive Ring demo supporting 3 to 8 slots and hover-to-return",
      floatPill: "3–8 slots · Hover to return to previous app",
      ringControlsAria: "Ring interactive controls",
      slotCountGroupAria: "Switch visible slot count",
      slotCountLabel: "Slots",
      replayBloom: "Replay Bloom",
      downloadArm: "Download Apple Silicon",
      downloadIntel: "Download Intel",
      featuresHeading: "Features",
      card1Title: "Zero System Permissions",
      card1Body: "No Accessibility or Input Monitoring needed; drag-and-drop DMG install ready out of the box.",
      card2Title: "Six Actions & Custom Icons",
      card2Body: "Apps, URLs, files, Shortcuts, 6 system actions, and edge-safe sub-arc folders with custom icons and names.",
      actionTileApp: "Apps",
      actionTileWeb: "Web URLs & Deep Links",
      actionTileFile: "Files & Folders",
      actionTileShortcut: "Apple Shortcuts",
      actionTileSystem: "6 Permission-Free System Actions",
      actionTileFolder: "Concentric Outer-Arc Folders",
      card3Title: "Hover to Return",
      card3Body: "Hover the frontmost app and release or click to switch right back.",
      returnFrom: "Notes",
      returnTo: "Back to Safari",
      card4Title: "Three Triggers",
      card4Body: "Double-tap Option, Command, or record a custom key combo.",
      customKeyLabel: "Custom",
      card5Title: "Dock or Menu-Bar-Only",
      card5Body: "Hide the Dock icon freely with anti-lockout protection and native Launch at Login.",
      menuBarIconTitle: "Ring Menu Bar Icon",
      menuBarMockLabel: "Menu-Bar-Only Mode",
      card6Title: "Light / Dark & 3 Ring Sizes",
      card6Body: "Warm-ceramic Light and charcoal Dark themes with Compact, Standard, and Spacious presets.",
      card7Title: "Trackpad Haptic Detents",
      card7Body: "Force Touch detent feedback as you sweep across main-ring slots and outer-arc folder items.",
      card8Title: "Bilingual Interface",
      card8Body: "Follows macOS language or locks to Simplified Chinese or English instantaneously.",
      guideHeading: "Get Started in 3 Steps",
      step1Title: "Drag to Applications",
      step1Body: "Download the DMG for your Mac and drag Ring.app onto Applications.",
      step2Title: "Allow First Launch",
      step2Body: "If macOS prompts, click Open Anyway in Privacy & Security.",
      step3Title: "Release or Click to Launch",
      step3Body: "Summon the ring, aim at a slot, and release or click to act.",
      downloadHeading: "Start using Ring",
      footerLicense: "MIT License",
      footerReleases: "Releases",
      keyRollerTitle: "Click to switch modifier key, hover to pause",
      keyRollerAria: function (cur, next) {
        return "Trigger modifier: showing " + cur + ", click to switch to " + next;
      },
      returnLabel: function (prevApp) {
        return "Back to " + prevApp;
      },
      hintInitial: "Simulated frontmost: Notes · Previous: Safari · Hover Notes to preview Return badge",
      hintHoverReturn: function (prevApp) {
        return "Hover Return active: release or click to switch back to " + prevApp + " without hiding Notes";
      },
      hintHoverEmpty: "Empty slot: releasing cancels safely; add apps, URLs, files, or actions in Settings",
      hintHoverApp: "Simulated frontmost: Notes · Hover Notes to preview the Return arrow",
      hintLeaveRestore: "Restored Notes icon · Hover any slot to keep exploring",
      hintClickReturn: "Simulated switch: switched back to Safari while keeping Notes visible",
      hintClickEmpty: "Empty slots never launch; Esc or center dead zone also cancels",
      hintClickApp: function (name) {
        return "Simulated launch: \"" + name + "\" ready (releases immediately on macOS)";
      },
      hintSlotCount: function (count) {
        return "Switched to " + count + " evenly spaced slots (Ring supports 3–8 visible slots)";
      },
      hintReduceMotion: "Reduce Motion is enabled; Ring appears and dismisses instantly",
      hintBloom: "Playing gentle bloom scale-and-fade entrance (0–2000ms configurable)",
      versionMeta: function (ver) {
        return "v" + ver + " · macOS 13 or later · Open Source · Allow in Privacy & Security on first launch";
      },
      versionCompact: function (ver) {
        return "v" + ver + " · macOS 13+ · MIT Open Source";
      },
      versionShort: function (ver) {
        return "v" + ver + " · macOS 13+";
      }
    }
  };

  function detectInitialLang() {
    try {
      var saved = window.localStorage.getItem(LANG_STORAGE_KEY);
      if (saved === "zh" || saved === "en") return saved;
    } catch (e) {
      // Ignore storage failures.
    }
    var browserLang = String((navigator.languages && navigator.languages[0]) || navigator.language || "zh").toLowerCase();
    return browserLang.indexOf("zh") === 0 ? "zh" : "en";
  }

  var currentLang = detectInitialLang();
  var currentVersion = BASELINE_VERSION;
  var langChangeListeners = [];

  function t() {
    return I18N[currentLang] || I18N.zh;
  }

  function renderVersionNodes() {
    var dict = t();
    Array.prototype.forEach.call(document.querySelectorAll("[data-version-meta]"), function (el) {
      el.textContent = dict.versionMeta(currentVersion);
    });
    Array.prototype.forEach.call(document.querySelectorAll("[data-version-compact]"), function (el) {
      el.textContent = dict.versionCompact(currentVersion);
    });
    Array.prototype.forEach.call(document.querySelectorAll("[data-version-short]"), function (el) {
      el.textContent = dict.versionShort(currentVersion);
    });
  }

  function applyLanguage(lang, persist) {
    currentLang = lang === "en" ? "en" : "zh";
    if (persist) {
      try {
        window.localStorage.setItem(LANG_STORAGE_KEY, currentLang);
      } catch (e) {
        // Ignore storage failures.
      }
    }

    var dict = t();
    document.documentElement.lang = dict.htmlLang;
    document.title = dict.docTitle;

    Array.prototype.forEach.call(document.querySelectorAll("[data-i18n]"), function (el) {
      var key = el.getAttribute("data-i18n");
      if (key && typeof dict[key] === "string") {
        el.textContent = dict[key];
      }
    });

    Array.prototype.forEach.call(document.querySelectorAll("[data-i18n-aria-label]"), function (el) {
      var key = el.getAttribute("data-i18n-aria-label");
      if (key && typeof dict[key] === "string") {
        el.setAttribute("aria-label", dict[key]);
      }
    });

    Array.prototype.forEach.call(document.querySelectorAll("[data-i18n-title]"), function (el) {
      var key = el.getAttribute("data-i18n-title");
      if (key && typeof dict[key] === "string") {
        el.setAttribute("title", dict[key]);
      }
    });

    Array.prototype.forEach.call(document.querySelectorAll("#lang-switch .lang-btn"), function (btn) {
      var active = btn.getAttribute("data-lang") === currentLang;
      btn.classList.toggle("is-active", active);
      btn.setAttribute("aria-pressed", active ? "true" : "false");
    });

    renderVersionNodes();
    langChangeListeners.forEach(function (fn) {
      fn();
    });
  }

  /* ------------------------------------------------------------
   * 0. Bilingual Switcher (中文 / EN)
   * ------------------------------------------------------------ */
  (function initLangSwitcher() {
    var container = document.getElementById("lang-switch");
    if (!container) return;
    Array.prototype.forEach.call(container.querySelectorAll(".lang-btn"), function (btn) {
      btn.addEventListener("click", function () {
        var next = btn.getAttribute("data-lang");
        if (next && next !== currentLang) {
          applyLanguage(next, true);
        }
      });
    });
  })();

  /* ------------------------------------------------------------
   * 1. Hero Modifier Key Roller (Option <-> Command)
   * ------------------------------------------------------------ */
  (function initKeyRoller() {
    var btn = document.getElementById("key-roller");
    var track = document.getElementById("key-roller-track");
    if (!btn || !track) return;

    var step = 0; // 0 = Option, 1 = Command, 2 = cloned Option
    var paused = false;
    var timer = null;
    var resetting = false;

    function currentKeyName() {
      return step === 1 ? "Command" : "Option";
    }

    function updateAria() {
      var cur = currentKeyName();
      var next = cur === "Option" ? "Command" : "Option";
      var dict = t();
      btn.setAttribute("aria-label", dict.keyRollerAria(cur, next));
      btn.setAttribute("title", dict.keyRollerTitle);
    }

    function applyStep(animate) {
      if (!animate || reduceMotion) {
        track.classList.add("no-transition");
        track.style.transform = "translateY(" + (-step * 33.333333).toFixed(4) + "%)";
        void track.offsetHeight;
        track.classList.remove("no-transition");
      } else {
        track.style.transform = "translateY(" + (-step * 33.333333).toFixed(4) + "%)";
      }
      updateAria();
    }

    function snapToZero() {
      if (step !== 2) return;
      step = 0;
      applyStep(false);
      resetting = false;
    }

    track.addEventListener("transitionend", function (e) {
      if (e.propertyName === "transform" && step === 2) {
        snapToZero();
      }
    });

    function advance(animate) {
      if (resetting) snapToZero();
      if (reduceMotion) {
        step = step === 0 ? 1 : 0;
        applyStep(false);
        return;
      }
      step += 1;
      if (step === 2) {
        resetting = true;
        setTimeout(snapToZero, 640);
      }
      applyStep(animate);
    }

    function startTimer() {
      if (reduceMotion || timer !== null) return;
      timer = window.setInterval(function () {
        if (!paused && !document.hidden) {
          advance(true);
        }
      }, 2600);
    }

    btn.addEventListener("click", function () {
      advance(!reduceMotion);
    });

    btn.addEventListener("mouseenter", function () { paused = true; });
    btn.addEventListener("mouseleave", function () { paused = false; });
    btn.addEventListener("focusin", function () { paused = true; });
    btn.addEventListener("focusout", function () { paused = false; });

    langChangeListeners.push(updateAria);
    updateAria();
    startTimer();
  })();

  /* ------------------------------------------------------------
   * 2. Interactive 3-8 Slot Warm-Paper Ring Demo
   * ------------------------------------------------------------ */
  (function initRingDemo() {
    var ringEl = document.getElementById("ring-demo");
    var slotsList = document.getElementById("ring-slots");
    var labelEl = document.getElementById("ring-label");
    var cyanRotator = document.getElementById("ring-cyan-rotator");
    var hintEl = document.getElementById("demo-hint");
    var countGroup = document.getElementById("slot-count-control");
    var replayBtn = document.getElementById("replay-bloom");
    if (!ringEl || !slotsList || !labelEl || !cyanRotator) return;

    var slots = Array.prototype.slice.call(slotsList.querySelectorAll(".slot"));
    var visibleCount = 8;
    var activeIndex = 2; // Starts on Option A showcase: slot 2 (Notes -> Return to Safari)
    var showcaseActive = true;
    var glowDeg = 90;
    var lastHintRender = function () { return t().hintInitial; };

    function slotDisplayName(slot) {
      if (!slot) return "";
      if (currentLang === "en" && slot.dataset.nameEn) return slot.dataset.nameEn;
      if (currentLang === "zh" && slot.dataset.nameZh) return slot.dataset.nameZh;
      return slot.dataset.name || "";
    }

    function slotAngle(index, count) {
      return (index * 360) / count;
    }

    function moveGlowTo(targetDeg, isEmpty) {
      var currentMod = ((glowDeg % 360) + 360) % 360;
      var targetMod = ((targetDeg % 360) + 360) % 360;
      var delta = ((targetMod - currentMod + 540) % 360) - 180;
      glowDeg += delta;
      cyanRotator.style.transform = "rotate(" + glowDeg.toFixed(2) + "deg)";
      cyanRotator.classList.toggle("is-dimmed", Boolean(isEmpty));
    }

    function renderActiveState() {
      var dict = t();
      slots.forEach(function (slot, idx) {
        var isVisible = idx < visibleCount;
        var isCurrent = isVisible && idx === activeIndex;
        var isFg = slot.dataset.foreground === "true";
        slot.classList.toggle("is-active", isCurrent);
        slot.classList.toggle("is-returning", Boolean(isCurrent && isFg));
        var btn = slot.querySelector(".slot-btn");
        if (btn) {
          var localizedName = slotDisplayName(slot);
          if (slot.dataset.kind === "empty") {
            btn.setAttribute("aria-label", localizedName + " " + (idx + 1));
          } else {
            btn.setAttribute("aria-label", localizedName);
          }
        }
      });

      if (activeIndex !== null && activeIndex < visibleCount) {
        var activeSlot = slots[activeIndex];
        var isFgSlot = activeSlot.dataset.foreground === "true";
        var isEmpty = activeSlot.dataset.kind === "empty";
        var name = slotDisplayName(activeSlot);
        var prevApp = activeSlot.dataset.prevApp || "";
        labelEl.textContent = isFgSlot ? dict.returnLabel(prevApp) : name;
        moveGlowTo(slotAngle(activeIndex, visibleCount), isEmpty);
      } else {
        labelEl.textContent = "Ring";
        cyanRotator.classList.add("is-dimmed");
      }
    }

    function layoutSlots(count) {
      visibleCount = Math.max(3, Math.min(8, count));
      ringEl.setAttribute("data-slots", String(visibleCount));
      slots.forEach(function (slot, idx) {
        var visible = idx < visibleCount;
        slot.classList.toggle("is-hidden", !visible);
        var btn = slot.querySelector(".slot-btn");
        if (btn) btn.tabIndex = visible ? 0 : -1;
        if (visible) {
          slot.style.setProperty("--a", slotAngle(idx, visibleCount).toFixed(2) + "deg");
        }
      });

      if (activeIndex !== null && activeIndex >= visibleCount) {
        activeIndex = 0;
      }
      renderActiveState();
    }

    function setHint(fn) {
      lastHintRender = fn;
      if (hintEl) hintEl.textContent = fn();
    }

    function selectSlot(index, fromInteraction) {
      if (index < 0 || index >= visibleCount) return;
      if (fromInteraction) showcaseActive = false;
      activeIndex = index;
      renderActiveState();
    }

    slots.forEach(function (slot, idx) {
      var btn = slot.querySelector(".slot-btn");
      if (!btn) return;

      btn.addEventListener("pointerenter", function () {
        selectSlot(idx, true);
        if (slot.dataset.foreground === "true") {
          setHint(function () {
            return t().hintHoverReturn(slot.dataset.prevApp || "Safari");
          });
        } else if (slot.dataset.kind === "empty") {
          setHint(function () { return t().hintHoverEmpty; });
        } else {
          setHint(function () { return t().hintHoverApp; });
        }
      });

      btn.addEventListener("pointerleave", function () {
        if (showcaseActive) return;
        if (activeIndex === idx) {
          activeIndex = null;
          renderActiveState();
          if (slot.dataset.foreground === "true") {
            setHint(function () { return t().hintLeaveRestore; });
          }
        }
      });

      btn.addEventListener("focus", function () {
        selectSlot(idx, true);
      });

      btn.addEventListener("blur", function () {
        if (showcaseActive) return;
        window.requestAnimationFrame(function () {
          if (!slotsList.contains(document.activeElement) && activeIndex === idx) {
            activeIndex = null;
            renderActiveState();
          }
        });
      });

      btn.addEventListener("click", function () {
        selectSlot(idx, true);
        slot.classList.add("is-clicked");
        window.setTimeout(function () {
          slot.classList.remove("is-clicked");
        }, 180);

        if (slot.dataset.foreground === "true") {
          setHint(function () { return t().hintClickReturn; });
        } else if (slot.dataset.kind === "empty") {
          setHint(function () { return t().hintClickEmpty; });
        } else {
          setHint(function () { return t().hintClickApp(slotDisplayName(slot)); });
        }
      });
    });

    ringEl.addEventListener("pointerleave", function () {
      if (showcaseActive) return;
      activeIndex = null;
      renderActiveState();
      setHint(function () { return t().hintLeaveRestore; });
    });

    if (countGroup) {
      var countButtons = Array.prototype.slice.call(countGroup.querySelectorAll(".seg-btn"));
      countButtons.forEach(function (b) {
        b.addEventListener("click", function () {
          var nextCount = parseInt(b.dataset.count || "8", 10);
          countButtons.forEach(function (item) {
            var active = item === b;
            item.classList.toggle("is-active", active);
            item.setAttribute("aria-pressed", active ? "true" : "false");
          });
          layoutSlots(nextCount);
          setHint(function () { return t().hintSlotCount(nextCount); });
        });
      });
    }

    function playBloom() {
      if (reduceMotion) return;
      ringEl.classList.remove("is-blooming");
      void ringEl.offsetWidth;
      ringEl.classList.add("is-blooming");
    }

    if (replayBtn) {
      replayBtn.addEventListener("click", function () {
        if (reduceMotion) {
          setHint(function () { return t().hintReduceMotion; });
          return;
        }
        playBloom();
        setHint(function () { return t().hintBloom; });
      });
    }

    langChangeListeners.push(function () {
      renderActiveState();
      if (hintEl) hintEl.textContent = lastHintRender();
    });

    // Initial layout & gentle entrance bloom
    layoutSlots(8);
    if (!reduceMotion) {
      ringEl.classList.add("is-blooming");
    }

    // Gentle 3D tilt parallax (desktop fine pointer + motion allowed)
    var stage = document.querySelector(".hero-stage");
    var tilt = document.querySelector(".hero-tilt");
    var heroSection = document.querySelector(".hero-section");
    if (!reduceMotion && finePointer && stage && tilt) {
      var targetX = 0, targetY = 0, curX = 0, curY = 0;
      var maxDeg = 4.2;

      window.addEventListener("mousemove", function (e) {
        var r = stage.getBoundingClientRect();
        if (e.clientY < r.top - 140 || e.clientY > r.bottom + 140) {
          targetX = 0;
          targetY = 0;
          return;
        }
        var dx = (e.clientX - (r.left + r.width / 2)) / (r.width / 2);
        var dy = (e.clientY - (r.top + r.height / 2)) / (r.height / 2);
        dx = Math.max(-1, Math.min(1, dx));
        dy = Math.max(-1, Math.min(1, dy));
        targetX = dx * maxDeg;
        targetY = -dy * maxDeg;
      }, { passive: true });

      if (heroSection) {
        heroSection.addEventListener("mouseleave", function () {
          targetX = 0;
          targetY = 0;
        });
      }

      function tick() {
        curX += (targetX - curX) * 0.12;
        curY += (targetY - curY) * 0.12;
        if (Math.abs(curX) < 0.01 && targetX === 0) curX = 0;
        if (Math.abs(curY) < 0.01 && targetY === 0) curY = 0;
        tilt.style.transform = "rotateY(" + curX.toFixed(3) + "deg) rotateX(" + curY.toFixed(3) + "deg)";
        window.requestAnimationFrame(tick);
      }
      window.requestAnimationFrame(tick);
    }
  })();

  // Apply initial language (respecting localStorage or browser locale) after listeners register.
  applyLanguage(currentLang, false);

  /* ------------------------------------------------------------
   * 3. Silent Latest Release Probe (strictly > baseline 0.6.1)
   * ------------------------------------------------------------ */
  (function probeLatestRelease() {
    if (typeof window.fetch !== "function") return;

    function parseSemver(v) {
      var m = /^v?(\d+)\.(\d+)\.(\d+)$/.exec((v || "").trim());
      if (!m) return null;
      return [parseInt(m[1], 10), parseInt(m[2], 10), parseInt(m[3], 10)];
    }

    function isNewer(remote, base) {
      var a = parseSemver(remote);
      var b = parseSemver(base);
      if (!a || !b) return false;
      for (var i = 0; i < 3; i += 1) {
        if (a[i] > b[i]) return true;
        if (a[i] < b[i]) return false;
      }
      return false;
    }

    var controller = typeof AbortController === "function" ? new AbortController() : null;
    var timeoutId = controller ? window.setTimeout(function () { controller.abort(); }, 2500) : null;

    fetch("https://api.github.com/repos/" + REPO + "/releases/latest", {
      headers: { Accept: "application/vnd.github+json" },
      signal: controller ? controller.signal : undefined
    })
      .then(function (res) {
        if (!res.ok) return null;
        return res.json();
      })
      .then(function (release) {
        if (!release || release.prerelease || release.draft) return;
        var tag = String(release.tag_name || "");
        var cleanVer = tag.replace(/^v/, "");
        if (!isNewer(cleanVer, BASELINE_VERSION)) return;

        var assets = Array.isArray(release.assets) ? release.assets : [];
        var armName = "Ring-" + cleanVer + "-apple-silicon.dmg";
        var intelName = "Ring-" + cleanVer + "-intel.dmg";
        var armAsset = null;
        var intelAsset = null;

        assets.forEach(function (asset) {
          if (!asset || !asset.browser_download_url) return;
          if (asset.name === armName) armAsset = asset.browser_download_url;
          if (asset.name === intelName) intelAsset = asset.browser_download_url;
        });

        if (!armAsset || !intelAsset) return;

        currentVersion = cleanVer;

        Array.prototype.forEach.call(document.querySelectorAll('[data-download="apple-silicon"]'), function (el) {
          el.setAttribute("href", armAsset);
        });
        Array.prototype.forEach.call(document.querySelectorAll('[data-download="intel"]'), function (el) {
          el.setAttribute("href", intelAsset);
        });
        renderVersionNodes();
      })
      .catch(function () {
        // Keep static baseline 0.6.1 silently on network/rate-limit failures.
      })
      .finally(function () {
        if (timeoutId !== null) window.clearTimeout(timeoutId);
      });
  })();
})();
