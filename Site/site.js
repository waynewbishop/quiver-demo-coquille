// The correction example in the hero, and the screen tabs on phones. No network, no storage.
(function () {
  "use strict";

  var $ = function (id) { return document.getElementById(id); };

  // Hero: tap the underline to see the rule, show the fix, then apply it, as in the app.
  var mistake = $("mistake");
  if (mistake) {
    var fixed = $("fixed"), hint = $("hint"), card = $("issue-card"), corrected = $("corrected");
    var dot = $("dot"), count = $("count");
    var phrase = $("card-phrase"), fixRow = $("card-fix"), showFix = $("showfix"), applyFix = $("applyfix");
    var play = $("play"), playLabel = $("play-label");
    var speech = window.speechSynthesis;

    // Stops any playback and puts the Play button back to its resting label.
    var stopPlaying = function () {
      if (speech) { speech.cancel(); }
      playLabel.textContent = "Play";
      play.setAttribute("aria-label", "Read aloud in French");
    };

    // Reads the corrected sentence in French with the device's own voice, or stops it.
    var togglePlay = function () {
      if (speech.speaking) { stopPlaying(); return; }
      var utterance = new SpeechSynthesisUtterance("Nous avons acheté un fromage.");
      utterance.lang = "fr-FR";
      utterance.onend = stopPlaying;
      playLabel.textContent = "Stop";
      play.setAttribute("aria-label", "Stop");
      speech.speak(utterance);
    };

    // Draws the example: card open or closed, fix revealed or not, sentence fixed or not.
    var render = function (open, revealed, isFixed) {
      mistake.hidden = isFixed;
      fixed.hidden = !isFixed;
      hint.hidden = open || isFixed;
      card.hidden = !open || isFixed;
      phrase.hidden = revealed;
      fixRow.hidden = !revealed;
      showFix.hidden = revealed;
      applyFix.hidden = !revealed;
      corrected.hidden = !isFixed;
      mistake.setAttribute("aria-expanded", open ? "true" : "false");
      mistake.style.background = open ? "#fde3e1" : "transparent";
      dot.style.background = isFixed ? "#19805a" : "#e5322d";
      count.textContent = isFixed ? "All clear" : "1 to look at";
      // As in the app, Play stays off until no errors are left.
      play.disabled = !isFixed;
      play.style.opacity = isFixed ? "1" : ".45";
      play.style.cursor = isFixed ? "pointer" : "default";
      if (!isFixed) { stopPlaying(); }
    };

    mistake.addEventListener("click", function () { render(true, false, false); });
    $("ignore").addEventListener("click", function () { render(false, false, false); mistake.focus(); });
    showFix.addEventListener("click", function () { render(true, true, false); applyFix.focus(); });
    applyFix.addEventListener("click", function () { render(false, false, true); $("reset").focus(); });
    $("reset").addEventListener("click", function () { render(false, false, false); mistake.focus(); });
    // Play appears only where the browser can speak; the page works the same without it.
    if (speech && window.SpeechSynthesisUtterance) {
      play.hidden = false;
      play.addEventListener("click", togglePlay);
    }
    render(false, false, false);
  }

  // Phones: one app screen at a time.
  var tabs = document.querySelectorAll(".tab");
  var panels = document.querySelectorAll("[data-panel]");
  tabs.forEach(function (tab) {
    tab.addEventListener("click", function () {
      var chosen = tab.getAttribute("data-tab");
      tabs.forEach(function (t) { t.setAttribute("aria-pressed", t === tab ? "true" : "false"); });
      panels.forEach(function (p) { p.hidden = p.getAttribute("data-panel") !== chosen; });
    });
  });
})();
