import { router } from '@kit.ArkUI';
import { AppPrefs } from '../utils/AppPrefs';
import { colors, STORAGE_KEY_IS_DARK, STORAGE_KEY_THEME } from '../theme/Theme';
import { PillNavigationBar, NavItem } from '../components/NavigationComponents';
import { SchedulePage } from './SchedulePage';
import { TodayPage } from './TodayPage';
import { ManagementPage } from './ManagementPage';
import { MinePage } from './MinePage';

@Entry
@Component
struct MainPage {
  @State selectedIndex: number = 0;
  @StorageProp(STORAGE_KEY_IS_DARK) isDark: boolean = false;
  @StorageProp(STORAGE_KEY_THEME) private themeKey4Refresh: string = 'default';
  private navItems: NavItem[] = MainPage.createNavItems();

  private static createNavItems(): NavItem[] {
    const items: NavItem[] = [];
    const schedule = new NavItem();
    schedule.icon = $r('sys.symbol.calendar');
    schedule.label = '课表';
    schedule.route = 'pages/SchedulePage';
    items.push(schedule);
    const today = new NavItem();
    today.icon = $r('sys.symbol.calendar_badge_clock');
    today.label = '今日';
    today.route = 'pages/TodayPage';
    items.push(today);
    const manage = new NavItem();
    manage.icon = $r('sys.symbol.gearshape');
    manage.label = '课表管理';
    manage.route = 'pages/ManagementPage';
    items.push(manage);
    const mine = new NavItem();
    mine.icon = $r('sys.symbol.person');
    mine.label = '我的';
    mine.route = 'pages/MinePage';
    items.push(mine);
    return items;
  }

  async aboutToAppear(): Promise<void> {
    try {
      await AppPrefs.init(getContext(this));

    } catch (e) {
      console.error(`[MainPage] aboutToAppear failed: ${e}`);
    }
  }

  private selectTab(index: number): void {
    this.selectedIndex = index;
  }

  build() {
    Column() {
      Stack() {
        if (this.selectedIndex === 0) {
          SchedulePage({
            onGoManage: () => { this.selectedIndex = 2; }
          });
        } else if (this.selectedIndex === 1) {
          TodayPage();
        } else if (this.selectedIndex === 2) {
          ManagementPage({
            onImportRequested: () => { router.pushUrl({ url: 'pages/imports/JwImportPage' }); },
            onCreateRequested: (tableId: number) => { router.pushUrl({ url: 'pages/EditTablePage', params: { tableId: tableId } }); },
            onManualAddRequested: (tableId: number) => { router.pushUrl({ url: 'pages/AddCoursePage', params: { tableId: tableId } }); },
            onEditRequested: (tableId: number) => { router.pushUrl({ url: 'pages/EditTablePage', params: { tableId: tableId } }); }
          });
        } else {
          MinePage();
        }
      }
      .layoutWeight(1)
      .width('100%');

      PillNavigationBar({
        selectedIndex: this.selectedIndex,
        items: this.navItems,
        isDark: this.isDark,
        onSelect: (index: number) => { this.selectTab(index); }
      });
    }
    .width('100%')
    .height('100%')
    .backgroundColor(colors(this.isDark).background);
  }
}