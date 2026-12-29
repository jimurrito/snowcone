// Fills in the latest live CD release from the GitHub API.
// Without JS, or if the API is unreachable/rate limited, the static
// "releases/latest" links in the page still work.
(function () {
  var REPO = "jimurrito/snowcone";
  var api = "https://api.github.com/repos/" + REPO + "/releases?per_page=20";

  function fmtSize(bytes) {
    return (bytes / (1024 * 1024 * 1024)).toFixed(2) + " GB";
  }

  fetch(api, { headers: { Accept: "application/vnd.github+json" } })
    .then(function (r) { if (!r.ok) throw new Error(r.status); return r.json(); })
    .then(function (releases) {
      var rel = releases.find(function (r) {
        return !r.draft && !r.prerelease && /^livecd-/.test(r.tag_name);
      });
      if (!rel) return;

      var date = new Date(rel.published_at).toLocaleDateString(undefined, {
        year: "numeric", month: "long", day: "numeric",
      });
      document.querySelectorAll("[data-release-note]").forEach(function (el) {
        el.textContent = "Latest: " + rel.tag_name + " (" + date + ")";
      });

      var assets = {};
      rel.assets.forEach(function (a) { assets[a.name] = a; });
      document.querySelectorAll("[data-asset]").forEach(function (el) {
        var kind = el.getAttribute("data-asset");
        var name = kind === "SHA256SUMS" ? kind : "snowcone-" + rel.tag_name + "." + kind;
        var a = assets[name];
        if (!a) return;
        el.href = a.browser_download_url;
        el.textContent = name;
        var size = el.parentElement.querySelector("[data-size]");
        if (size && kind !== "SHA256SUMS") size.textContent = fmtSize(a.size);
      });
    })
    .catch(function () { /* keep the static links */ });
})();
