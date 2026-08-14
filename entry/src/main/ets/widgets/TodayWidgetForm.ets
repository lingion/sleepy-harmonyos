import { TodayWidgetCard } from './WidgetCards';

@Entry
@Component
struct TodayWidgetForm {
  build() {
    Column() {
      TodayWidgetCard();
    }
  }
}