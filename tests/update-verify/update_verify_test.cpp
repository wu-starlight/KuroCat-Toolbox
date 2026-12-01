// Tests for shared/UpdateVerify.hpp
//   c++ -std=c++17 -O2 -I shared tests/update-verify/update_verify_test.cpp -o /tmp/update_verify_test && /tmp/update_verify_test
#include "UpdateVerify.hpp"

#include <cstdio>
#include <cstdlib>
#include <string>

using namespace kuro_update;

static int g_failures = 0;
#define CHECK(cond) do { if (!(cond)) { std::fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); ++g_failures; } } while (0)

static const char* kRelease = R"JSON({
  "url": "https://api.github.com/repos/wu-starlight/KuroCat-Toolbox/releases/1",
  "html_url": "https://evil.example/releases/tag/v1.5.3",
  "tag_name": "v1.5.3",
  "draft": false,
  "prerelease": false,
  "author": { "login": "wu-starlight", "id": 1, "site_admin": false },
  "assets": [
    {
      "url": "https://api.github.com/repos/wu-starlight/KuroCat-Toolbox/releases/assets/1",
      "name": "KuroCat-Toolbox-Linux-x86_64.tar.gz",
      "label": null,
      "uploader": { "login": "github-actions[bot]", "id": 41898282, "type": "Bot" },
      "size": 412345,
      "digest": "sha256:95bdc9b6847fb8eac99e7277941bc5687f0d84001e0de01a76ee1991fa261543",
      "browser_download_url": "https://evil.example/KuroCat-Toolbox-Linux-x86_64.tar.gz"
    },
    {
      "name": "KuroCat-Toolbox-macOS-universal.zip",
      "digest": "SHA256:0DCE29D2B7B8145E3CEF456D70A8539F500B4A50DFD7A7389E2B6A4532E0E8BE",
      "browser_download_url": "https://github.com/wu-starlight/KuroCat-Toolbox/releases/download/v1.5.3/KuroCat-Toolbox-macOS-universal.zip"
    },
    {
      "name": "KuroCat-Toolbox-Windows-x64.exe",
      "digest": null,
      "browser_download_url": "https://github.com/wu-starlight/KuroCat-Toolbox/releases/download/v1.5.3/KuroCat-Toolbox-Windows-x64.exe"
    },
    {
      "name": "KuroCat-Toolbox-Linux-arm64.tar.gz",
      "digest": "sha256:1234",
      "note": "unicode 猫 🐈 and escapes \" \\ \/"
    }
  ]
})JSON";

int main() {
    // SHA-256 known-answer tests (FIPS 180-2 examples)
    CHECK(sha256Hex("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
    CHECK(sha256Hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
    CHECK(sha256Hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq") ==
          "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1");
    {
        Sha256 s;
        std::string chunk(1000, 'a');
        for (int i = 0; i < 1000; ++i) s.update(chunk.data(), chunk.size());
        CHECK(s.finishHex() == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0");
    }
    {
        // Same digest no matter how the input is split.
        std::string data;
        for (int i = 0; i < 300; ++i) data.push_back(static_cast<char>(i * 7));
        Sha256 s;
        for (size_t i = 0; i < data.size(); i += 13) s.update(data.data() + i, std::min<size_t>(13, data.size() - i));
        CHECK(s.finishHex() == sha256Hex(data));
    }

    // File hashing
    {
        const char* path = "/tmp/kurocat_update_verify_test.bin";
        FILE* f = std::fopen(path, "wb");
        CHECK(f != nullptr);
        if (f) { std::fputs("abc", f); std::fclose(f); }
        CHECK(sha256FileHex(path) == sha256Hex("abc"));
        std::remove(path);
        CHECK(sha256FileHex("/nonexistent/kurocat") == "");
    }

    // Tag validation: only digits and dots, so it is safe inside a URL path.
    CHECK(isSafeVersionTag("v1.5.4"));
    CHECK(isSafeVersionTag("1.5.4"));
    CHECK(isSafeVersionTag("v1.5"));
    CHECK(isSafeVersionTag("v10.20.30.40"));
    CHECK(!isSafeVersionTag(""));
    CHECK(!isSafeVersionTag("v"));
    CHECK(!isSafeVersionTag("v1"));
    CHECK(!isSafeVersionTag("v1..2"));
    CHECK(!isSafeVersionTag("v1.2."));
    CHECK(!isSafeVersionTag("v1.2/../../evil"));
    CHECK(!isSafeVersionTag("v1.2?x=1"));
    CHECK(!isSafeVersionTag("v1.2.3-beta"));
    CHECK(!isSafeVersionTag("v1.2.3.4.5"));

    // Release parsing
    {
        ReleaseAsset r = parseGitHubRelease(kRelease, "KuroCat-Toolbox-Linux-x86_64.tar.gz");
        CHECK(r.ok && r.verifiable);
        CHECK(r.tag == "v1.5.3");
        CHECK(r.sha256 == "95bdc9b6847fb8eac99e7277941bc5687f0d84001e0de01a76ee1991fa261543");
        // URLs from the JSON are ignored; locations are rebuilt from constants.
        CHECK(r.pageUrl == "https://github.com/wu-starlight/KuroCat-Toolbox/releases/tag/v1.5.3");
        CHECK(r.githubPath == "/wu-starlight/KuroCat-Toolbox/releases/download/v1.5.3/KuroCat-Toolbox-Linux-x86_64.tar.gz");
    }
    {
        ReleaseAsset r = parseGitHubRelease(kRelease, "KuroCat-Toolbox-macOS-universal.zip");
        CHECK(r.verifiable);
        CHECK(r.sha256 == "0dce29d2b7b8145e3cef456d70a8539f500b4a50dfd7a7389e2b6a4532e0e8be"); // normalized
    }
    {
        ReleaseAsset r = parseGitHubRelease(kRelease, "KuroCat-Toolbox-Windows-x64.exe");
        CHECK(r.ok && !r.verifiable && r.sha256.empty()); // digest null -> notify only
    }
    {
        ReleaseAsset r = parseGitHubRelease(kRelease, "KuroCat-Toolbox-Linux-arm64.tar.gz");
        CHECK(r.ok && !r.verifiable); // malformed digest
    }
    {
        ReleaseAsset r = parseGitHubRelease(kRelease, "missing.zip");
        CHECK(r.ok && !r.verifiable);
    }
    CHECK(!parseGitHubRelease("", "x").ok);
    CHECK(!parseGitHubRelease("<html>rate limited</html>", "x").ok);
    CHECK(!parseGitHubRelease("{\"message\":\"API rate limit exceeded\"}", "x").ok);
    CHECK(!parseGitHubRelease("{\"tag_name\":\"v1.2/../x\",\"assets\":[]}", "x").ok);
    CHECK(!parseGitHubRelease("{\"tag_name\":\"v1.2.3\"", "x").ok); // truncated
    {
        std::string deep(200, '[');
        CHECK(!parseGitHubRelease(deep, "x").ok); // nesting limit
    }

    // Digest comparison
    const std::string d1 = "95bdc9b6847fb8eac99e7277941bc5687f0d84001e0de01a76ee1991fa261543";
    std::string d2 = d1;
    d2[63] = '4';
    CHECK(digestsMatch(d1, d1));
    CHECK(!digestsMatch(d1, d2));
    CHECK(!digestsMatch(d1, ""));
    CHECK(!digestsMatch("", ""));

    if (g_failures == 0) std::printf("update-verify: all tests passed\n");
    return g_failures == 0 ? EXIT_SUCCESS : EXIT_FAILURE;
}
