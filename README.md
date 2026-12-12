# FreeSilicon

Static website for publishing Apple Silicon macOS apps by **mbark foudda**.

## Files
- `index.html` - main page
- `style.css` - styles
- `script.js` - apps list + config (edit this)

## Quick setup
1. Open `script.js` and change:
   - `githubUsername`
   - `repoName` (if needed)
2. Update the CamOps links after you create your GitHub repo/release.
3. Add new apps by copying an item inside the `APPS` array.

## Publish on GitHub Pages
```bash
cd freesilicon
git init
git add .
git commit -m "Initial MBARK APPS site"
git branch -M main
git remote add origin https://github.com/YOUR_GITHUB_USERNAME/freesilicon.git
git push -u origin main
```

Then in GitHub:
- Repo Settings -> Pages -> Source: `Deploy from a branch`
- Branch: `main` / folder: `/ (root)`

Your site will be live at:
`https://YOUR_GITHUB_USERNAME.github.io/freesilicon/`

## Publish app download (Releases)
For each app (example: CamOps):
1. Create a repo like `camops`
2. Zip the app:
   ```bash
   ditto -c -k --sequesterRsrc --keepParent CamOps.app CamOps-macOS-arm64.zip
   ```
3. Create a GitHub Release and upload `CamOps-macOS-arm64.zip`
4. Put the release download URL in `script.js`

## macOS Gatekeeper note
Users may need:
```bash
xattr -cr /Applications/CamOps.app
open /Applications/CamOps.app
```
