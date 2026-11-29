import { fromJS } from 'immutable';

// react-intl cannot be loaded by this version of Jest, and only its message
// descriptors are needed here
jest.mock('react-intl', () => ({ defineMessages: messages => messages }));
import { excludeTypesFromFilter, excludeTypesFromSettings, filterIncludesType, settingTypeOf } from '../notifications';

describe('notification types of quotes', () => {
  it('handles edits of quoted posts as edits', () => {
    expect(settingTypeOf('quoted_update')).toEqual('update');
    expect(settingTypeOf('quote')).toEqual('quote');
  });

  it('shows quotes with mentions in the quick filter', () => {
    expect(filterIncludesType('mention', 'quote')).toBe(true);
    expect(filterIncludesType('mention', 'mention')).toBe(true);
    expect(filterIncludesType('reblog', 'quote')).toBe(false);
    expect(excludeTypesFromFilter('mention')).not.toContain('quote');
    expect(excludeTypesFromFilter('reblog')).toContain('quote');
    expect(excludeTypesFromFilter('reblog')).toContain('quoted_update');
  });

  it('hides edits of quoted posts with edits', () => {
    const state = shows => fromJS({ settings: { notifications: { shows } } });

    expect(excludeTypesFromSettings(state({ update: false, quote: true }))).toEqual(['update', 'quoted_update']);
    expect(excludeTypesFromSettings(state({ update: true, quote: false }))).toEqual(['quote']);
  });
});
