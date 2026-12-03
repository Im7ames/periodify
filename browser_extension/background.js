const homeworkUrl = 'https://www.bromcomvle.com/Homework';
let refreshing = false;

async function autoHomework() {
  if (refreshing) return {status: 'busy'};
  refreshing = true;
  let id;
  try {
    ({id} = await chrome.tabs.create({url: homeworkUrl, active: false}));
    const deadline = Date.now() + 10000;
    while (Date.now() < deadline) {
      const tab = await chrome.tabs.get(id);
      if (tab.status === 'complete') {
        const url = tab.url ? new URL(tab.url) : null;
        if (url?.origin !== 'https://www.bromcomvle.com' ||
            url.pathname.toLowerCase() !== '/homework') return {status: 'signIn'};
        const target = {tabId: id};
        await chrome.scripting.executeScript({target, files: ['capture.js', 'homework.js']});
        const [capture] = await chrome.scripting.executeScript({
          target,
          func: () => readPeriodifyHomework(readPeriodifyTable),
        });
        return {source: capture?.result};
      }
      await new Promise(resolve => setTimeout(resolve, 200));
    }
    return {status: 'failed'};
  } catch {
    return {status: 'failed'};
  } finally {
    if (id != null) await chrome.tabs.remove(id).catch(() => {});
    refreshing = false;
  }
}

chrome.runtime.onMessage.addListener((message, sender, respond) => {
  if (message?.action !== 'autoHomework' ||
      sender.id !== chrome.runtime.id ||
      sender.url !== chrome.runtime.getURL('popup.html')) return false;
  autoHomework().then(respond);
  return true;
});
