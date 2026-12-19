import { LitElement, html } from 'lit';
import { fetchHtml } from '/src/cf-bypass.js';
import storage from '/src/storage.js';

/**
 * <dc-list> — DC Inside 글 목록 데이터 프로바이더
 *
 * 역할: 데이터 fetch + 누적 버퍼 관리 + localStorage 연동
 * 뷰 렌더링: <list-view> 위임
 *
 * 버퍼 설계:
 *   _buffer       — 지금까지 fetch한 아이템 전체 누적 배열
 *   _nextApiPage  — 다음에 fetch할 API 페이지 번호
 *   _initialOffset — 복원할 버퍼 시작 인덱스 (localStorage에서 로드)
 *
 * 저장 데이터: { buffer, nextApiPage, hasMore, offset }
 */
export class DcList extends LitElement {
  static properties = {
    boardId:     { type: String },
    articles:    { type: Array },   // _buffer를 그대로 참조 (반응형 prop)
    galleryName: { type: String },
    loading:     { type: Boolean },
    error:       { type: String },
    hasMore:     { type: Boolean },
  };

  createRenderRoot() { return this; }

  constructor() {
    super();
    this.boardId = '';
    this.articles = [];
    this.galleryName = '';
    this.loading = true;
    this.error = null;
    this.hasMore = false;
    this._buffer = [];
    this._nextApiPage = 1;
    this._initialOffset = 0;
    this._initKey = ''; // 중복 초기화 방지
  }

  connectedCallback() {
    super.connectedCallback();
    if (this.boardId) this._initBoard();
  }

  willUpdate(changed) {
    if (changed.has('boardId') && this.boardId) {
      this.articles = [];
      this.loading = true;
      this.error = null;
      this.galleryName = '';
      this.hasMore = false;
      this._initBoard();
    }
  }

  _initBoard() {
    // 같은 boardId로 중복 호출 방지
    if (this._initKey === this.boardId) return;
    this._initKey = this.boardId;

    this._buffer = [];
    this._nextApiPage = 1;
    this._initialOffset = 0;

    try {
      const books = JSON.parse(storage.ArticleReaderRecentBooks || '[]');
      const saved = books.find(b => b.isListItem && b.boardId === this.boardId);
      if (saved?.offset) {
        this._initialOffset = saved.offset;
      }
    } catch {}

    // 저장 없음 → 첫 API 페이지 fetch
    this._fetchNextPage();
  }

  async _fetchNextPage() {
    if (this._fetching) return;
    this._fetching = true;
    this.loading = true;
    this.error = null;
    this.requestUpdate();
    try {
      while (true) {
        const baseUrl = `https://gall.dcinside.com/mgallery/board/lists/?id=${this.boardId}&page=${this._nextApiPage}`;
        const htmlText = await fetchHtml(baseUrl);
        const parser = new DOMParser();
        const data = parser.parseFromString(htmlText, 'text/html');

        if (data.querySelector('.delet') ||
            data.head.innerHTML.includes('해당 갤러리는 존재하지 않습니다')) {
          throw new Error('GALLERY_NOT_FOUND');
        }
        
        this.galleryName =
          data.querySelector('.page_head > * > * > *')?.firstChild?.textContent?.trim() ||
          this.boardId;

        const items = [];
        const rows = data.querySelectorAll('.gall_list tbody tr.ub-content');
        for (const row of rows) {
          if (row.classList.contains('notice_cont')) continue;
          if (!row.classList.contains('us-post')) continue;
          if (row.querySelector('.icon_notice')) continue;
          const no =
            row.getAttribute('data-no') ||
            row.querySelector('td.gall_num')?.textContent?.trim();
          if (!no) continue;
          const titleEl =
            row.querySelector('td.gall_tit a.ub-word') ||
            row.querySelector('td.gall_tit > a:not(.reply_num)');
          if (!titleEl) continue;
          const title = titleEl.textContent.trim();
          const author =
            row.querySelector('.nickname')?.getAttribute('title') ||
            row.querySelector('.nickname')?.textContent?.trim() ||
            row.querySelector('.wr_name')?.textContent?.trim() || '';
          items.push({ no, title, author });
        }

        this.hasMore = items.length >= 20;
        this._buffer = [...this._buffer, ...items];
        this._nextApiPage++;
        this.articles = [...this._buffer];
        
        // initialOffset까지 아이템이 채워질 때까지 혹은 더 이상 데이터가 없을 때까지 루프
        if (this._buffer.length > this._initialOffset || !this.hasMore) {
          break;
        }
      }
      
      this.loading = false;
      this._saveToRecent(this._initialOffset);
      this.requestUpdate();
    } catch (error) {
      this.error = error.message;
      this.loading = false;
      this.requestUpdate();
    } finally {
      this._fetching = false;
    }
  }

  _saveToRecent(offset) {
    try {
      let books = JSON.parse(storage.ArticleReaderRecentBooks || '[]');
      books = books.filter(b => !(b.isListItem && b.boardId === this.boardId));
      
      // buffer에서 offset 위치의 아이템의 no(글번호)나 제목을 저장하거나,
      // 단순히 offset 자체를 저장하여 복구 시 해당 위치까지 fetch 하도록 설계
      books.unshift({
        type: 'dcinside',
        boardId: this.boardId,
        articleNo: '',
        title: this.galleryName,
        isListItem: true,
        source: '/dc/list',
        offset, // 정확한 아이템 시작 위치
      });
      storage.ArticleReaderRecentBooks = JSON.stringify(books);
    } catch (e) {}
  }

  _onOffsetChanged(e) {
    this._saveToRecent(e.detail.offset);
  }

  _navigate(url) {
    window.history.pushState({}, '', url);
    window.dispatchEvent(new PopStateEvent('popstate'));
  }

  render() {
    return html`
      <list-view
        .articles=${this.articles}
        .boardTitle=${this.galleryName}
        .hasMore=${this.hasMore}
        .loading=${this.loading}
        .error=${this.error}
        .initialOffset=${this._initialOffset}
        .articleBasePath=${`/dc/article?boardId=${encodeURIComponent(this.boardId)}`}
        @load-more=${() => this._fetchNextPage()}
        @offset-changed=${(e) => this._onOffsetChanged(e)}
        @navigate-article=${(e) => this._navigate(e.detail.url)}
      ></list-view>
    `;
  }
}

customElements.define('dc-list', DcList);