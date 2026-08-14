import { WeekGridWidgetCard } from './WidgetCards';

@Entry
@Component
struct WeekGridWidgetForm {
  build() {
    Column() {
      WeekGridWidgetCard();
    }
  }
}