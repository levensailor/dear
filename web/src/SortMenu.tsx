import { useEffect, useRef } from 'react';
import { integrationSorts, isAscending, orderTitles, sortTitle, type FolderSort, type SortDirection } from './integrationSort.ts';

/** The Mac's Sort menu for an integration folder: what to sort by, then which way. */
export function SortMenu({ value, direction, change }: { value: FolderSort; direction: SortDirection; change: (value: FolderSort) => void }) {
  const details = useRef<HTMLDetailsElement>(null);
  const asc = isAscending(value, direction);
  const orders = orderTitles(value.sort);

  useEffect(() => {
    const close = (event: PointerEvent) => {
      if (details.current?.open && !details.current.contains(event.target as Node)) details.current.open = false;
    };
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape' && details.current?.open) {
        details.current.open = false;
        details.current.querySelector('summary')?.focus();
      }
    };
    document.addEventListener('pointerdown', close);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('pointerdown', close);
      document.removeEventListener('keydown', onKey);
    };
  }, []);

  return <details ref={details} className="sort-menu">
    <summary className="sort-trigger" title={`Sorted by ${sortTitle(value.sort).toLowerCase()}`} aria-label={`Sort, by ${sortTitle(value.sort).toLowerCase()}`}>
      <svg className="ui-icon" aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round">
        <path d="M7 4v16 M3 8l4-4 4 4 M17 20V4 M13 16l4 4 4-4" />
      </svg>
      Sort
    </summary>
    <div className="sort-popover">
      <fieldset>
        <legend>Sort By</legend>
        {integrationSorts.map(item => <label key={item.id}>
          <input type="radio" name="sort-by" checked={value.sort === item.id} onChange={() => change({ sort: item.id })} />
          <span>{item.title}</span>
        </label>)}
      </fieldset>
      <fieldset>
        <legend>Order</legend>
        <label>
          <input type="radio" name="sort-order" checked={asc} onChange={() => change({ sort: value.sort, ascending: true })} />
          <span>{orders.ascending}</span>
        </label>
        <label>
          <input type="radio" name="sort-order" checked={!asc} onChange={() => change({ sort: value.sort, ascending: false })} />
          <span>{orders.descending}</span>
        </label>
      </fieldset>
    </div>
  </details>;
}
