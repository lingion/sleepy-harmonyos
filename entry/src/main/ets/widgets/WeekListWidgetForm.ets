import { WeekListWidgetCard } from './WidgetCards';

@Entry
@Component
struct WeekListWidgetForm {
  build() {
    Column() {
      WeekListWidgetCard();
    }
  }
}